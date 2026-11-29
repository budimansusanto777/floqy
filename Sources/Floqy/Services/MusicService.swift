// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Combine
import Foundation
import ImageIO

/// Listens to Spotify & Apple Music playback notifications and controls active players via AppleScript.
@MainActor
final class MusicService: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var artworkImage: NSImage?
    @Published private(set) var installedSources: [MusicSource] = []
    @Published private(set) var runningSources: Set<MusicSource> = []
    @Published private(set) var launchingSource: MusicSource?

    private static let spotifyBundleID = "com.spotify.client"
    private static let appleMusicBundleID = "com.apple.Music"
    private static let artworkSession = URLSession(configuration: .ephemeral)
    private nonisolated static let appleScriptQueue = DispatchQueue(label: "floqy.music.applescript", qos: .utility)

    private var observers: [NSObjectProtocol] = []
    private var playbackTimer: Timer?
    private var playbackTimerInterval: TimeInterval = 0
    private var tickCount = 0
    private var cachedArtworkKey: String?
    private var appIcons: [MusicSource: NSImage] = [:]
    private var launchRefreshTask: Task<Void, Never>?
    private var isDisplayAsleep = false
    private var isExpandedVisible = false

    func start() {
        stop()
        refreshInstalledPlayers()

        let center = DistributedNotificationCenter.default()
        observers.append(
            center.addObserver(
                forName: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshRunningPlayer(preferred: .spotify)
                }
            }
        )
        observers.append(
            center.addObserver(
                forName: NSNotification.Name("com.apple.Music.playerInfo"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshRunningPlayer(preferred: .appleMusic)
                }
            }
        )

        Task { [weak self] in
            await self?.refreshRunningPlayer(preferred: nil)
        }
    }

    func stop() {
        launchRefreshTask?.cancel()
        launchRefreshTask = nil
        launchingSource = nil
        let center = DistributedNotificationCenter.default()
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        playbackTimer?.invalidate()
        playbackTimer = nil
        playbackTimerInterval = 0
    }

    func setDisplayAsleep(_ asleep: Bool) {
        guard isDisplayAsleep != asleep else { return }
        isDisplayAsleep = asleep
        if asleep {
            playbackTimer?.invalidate()
            playbackTimer = nil
            playbackTimerInterval = 0
        } else {
            syncPlaybackTimer()
            if track?.isPlaying == true {
                let preferred = track?.source
                Task { [weak self] in
                    await self?.refreshRunningPlayer(preferred: preferred)
                }
            }
        }
    }

    func setExpandedVisible(_ visible: Bool) {
        guard isExpandedVisible != visible else { return }
        isExpandedVisible = visible
        syncPlaybackTimer()
        if visible && !isDisplayAsleep && track?.isPlaying == true {
            let preferred = track?.source
            Task { [weak self] in
                await self?.refreshRunningPlayer(preferred: preferred)
            }
        }
    }

    func refreshInstalledPlayers() {
        var detected: [MusicSource] = []
        var icons: [MusicSource: NSImage] = [:]
        for source in MusicSource.allCases {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID(for: source)) {
                detected.append(source)
                icons[source] = NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        installedSources = detected
        appIcons = icons
    }

    func appIcon(for source: MusicSource) -> NSImage? {
        appIcons[source]
    }

    func openPlayer(_ source: MusicSource) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID(for: source)) else {
            refreshInstalledPlayers()
            return
        }

        launchRefreshTask?.cancel()
        launchingSource = source

        launchRefreshTask = Task { [weak self] in
            _ = try? await NSWorkspace.shared.openApplication(
                at: appURL,
                configuration: NSWorkspace.OpenConfiguration()
            )
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, let self else { return }
            await self.refreshRunningPlayer(preferred: source)
            self.launchingSource = nil
        }
    }

    // MARK: - Playback Controls

    func togglePlayPause() {
        guard let source = activeSource() else { return }
        if var current = track {
            current.isPlaying.toggle()
            track = current
            syncPlaybackTimer()
        }
        let appName = appleScriptAppName(for: source)
        Task { [weak self] in
            _ = await Self.runAppleScript("tell application \"\(appName)\" to playpause")
            await self?.refreshRunningPlayer(preferred: source)
        }
    }

    func nextTrack() {
        guard let source = activeSource() else { return }
        let appName = appleScriptAppName(for: source)
        Task { [weak self] in
            _ = await Self.runAppleScript("tell application \"\(appName)\" to next track")
            try? await Task.sleep(for: .milliseconds(250))
            await self?.refreshRunningPlayer(preferred: source)
        }
    }

    func previousTrack() {
        guard let source = activeSource() else { return }
        let appName = appleScriptAppName(for: source)
        Task { [weak self] in
            _ = await Self.runAppleScript("tell application \"\(appName)\" to previous track")
            try? await Task.sleep(for: .milliseconds(250))
            await self?.refreshRunningPlayer(preferred: source)
        }
    }

    func seek(to fraction: Double) {
        guard var current = track, current.duration > 0 else { return }
        let clamped = min(1.0, max(0.0, fraction))
        let targetSeconds = current.duration * clamped
        current.position = targetSeconds
        track = current

        let appName = appleScriptAppName(for: current.source)
        let formattedSeconds = String(format: "%.2f", targetSeconds)
        Task { [weak self] in
            _ = await Self.runAppleScript("tell application \"\(appName)\" to set player position to \(formattedSeconds)")
            await self?.refreshRunningPlayer(preferred: current.source)
        }
    }

    // MARK: - Metadata Polling

    private func activeSource() -> MusicSource? {
        if let current = track?.source, isAppRunning(bundleID(for: current)) {
            return current
        }
        if isAppRunning(Self.spotifyBundleID) { return .spotify }
        if isAppRunning(Self.appleMusicBundleID) { return .appleMusic }
        return nil
    }

    private func refreshRunningPlayer(preferred: MusicSource?) async {
        let spotifyRunning = isAppRunning(Self.spotifyBundleID)
        let musicRunning = isAppRunning(Self.appleMusicBundleID)

        var running: Set<MusicSource> = []
        if spotifyRunning { running.insert(.spotify) }
        if musicRunning { running.insert(.appleMusic) }
        runningSources = running

        let candidates: [MusicSource]
        switch preferred {
        case .spotify:
            candidates = (spotifyRunning ? [.spotify] : []) + (musicRunning ? [.appleMusic] : [])
        case .appleMusic:
            candidates = (musicRunning ? [.appleMusic] : []) + (spotifyRunning ? [.spotify] : [])
        case nil:
            candidates = (spotifyRunning ? [.spotify] : []) + (musicRunning ? [.appleMusic] : [])
        }

        guard !candidates.isEmpty else {
            track = nil
            artworkImage = nil
            cachedArtworkKey = nil
            syncPlaybackTimer()
            return
        }

        for source in candidates {
            if let fetched = await fetchTrack(from: source) {
                track = fetched
                launchingSource = nil
                syncPlaybackTimer()
                await loadArtworkIfNeeded(for: fetched)
                return
            }
        }

        track = nil
        artworkImage = nil
        cachedArtworkKey = nil
        syncPlaybackTimer()
    }

    private func syncPlaybackTimer() {
        if track?.isPlaying == true && !isDisplayAsleep {
            let desiredInterval: TimeInterval = isExpandedVisible ? 1.0 : 10.0
            if playbackTimer != nil && playbackTimerInterval == desiredInterval {
                return
            }
            playbackTimer?.invalidate()
            playbackTimer = nil
            playbackTimerInterval = desiredInterval
            tickCount = 0
            if isExpandedVisible {
                playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, var current = self.track, current.isPlaying else { return }
                        current.position = min(current.duration, current.position + 1.0)
                        self.track = current
                        self.tickCount += 1
                        if self.tickCount >= 10 {
                            self.tickCount = 0
                            await self.refreshRunningPlayer(preferred: current.source)
                        }
                    }
                }
            } else {
                playbackTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, let current = self.track, current.isPlaying else { return }
                        await self.refreshRunningPlayer(preferred: current.source)
                    }
                }
            }
        } else {
            playbackTimer?.invalidate()
            playbackTimer = nil
            playbackTimerInterval = 0
        }
    }

    private func fetchTrack(from source: MusicSource) async -> NowPlayingTrack? {
        let separator = "||FLOQY||"
        let script: String
        switch source {
        case .spotify:
            script = """
            tell application "Spotify"
                if player state is stopped then return ""
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set tDur to duration of current track
                set tPos to player position
                set tState to (player state as string)
                set tArt to artwork url of current track
                return tName & "\(separator)" & tArtist & "\(separator)" & tAlbum & "\(separator)" & tDur & "\(separator)" & tPos & "\(separator)" & tState & "\(separator)" & tArt
            end tell
            """
        case .appleMusic:
            script = """
            tell application "Music"
                if player state is stopped then return ""
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                set tDur to duration of current track
                set tPos to player position
                set tState to (player state as string)
                return tName & "\(separator)" & tArtist & "\(separator)" & tAlbum & "\(separator)" & tDur & "\(separator)" & tPos & "\(separator)" & tState
            end tell
            """
        }

        guard let output = await Self.runAppleScript(script), !output.isEmpty else {
            return nil
        }
        let parts = output.components(separatedBy: separator)
        guard parts.count >= 6 else { return nil }

        let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let rawDuration = parseAppleScriptNumber(parts[3])
        let durationSeconds = source == .spotify ? rawDuration / 1000.0 : rawDuration
        let positionSeconds = parseAppleScriptNumber(parts[4])
        let isPlaying = parts[5].lowercased().contains("playing")
        let artworkURL = parts.count >= 7 ? URL(string: parts[6].trimmingCharacters(in: .whitespacesAndNewlines)) : nil

        return NowPlayingTrack(
            title: title,
            artist: parts[1].trimmingCharacters(in: .whitespacesAndNewlines),
            album: parts[2].trimmingCharacters(in: .whitespacesAndNewlines),
            source: source,
            duration: max(0, durationSeconds),
            position: max(0, positionSeconds),
            isPlaying: isPlaying,
            artworkURL: artworkURL
        )
    }

    private func loadArtworkIfNeeded(for track: NowPlayingTrack) async {
        let key = "\(track.source.rawValue)::\(track.title)::\(track.artworkURL?.absoluteString ?? "")"
        guard key != cachedArtworkKey else { return }
        cachedArtworkKey = key

        if let url = track.artworkURL {
            guard MusicLogic.isTrustedArtworkURL(url) else {
                artworkImage = nil
                return
            }
            do {
                let (data, _) = try await Self.artworkSession.data(from: url)
                guard data.count <= 5_000_000 else {
                    if cachedArtworkKey == key {
                        artworkImage = nil
                    }
                    return
                }
                let cgThumb = await Task.detached(priority: .utility) {
                    Self.downscaledArtworkCGImage(from: data)
                }.value
                if cachedArtworkKey == key {
                    artworkImage = cgThumb.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
                        ?? NSImage(data: data)
                }
                return
            } catch {
                if cachedArtworkKey == key {
                    cachedArtworkKey = nil
                    artworkImage = nil
                }
                return
            }
        }

        if track.source == .appleMusic {
            let result: (cgImage: CGImage?, rawData: Data?) = await withCheckedContinuation { continuation in
                Self.appleScriptQueue.async {
                    let script = NSAppleScript(source: """
                    tell application "Music"
                        if (count of artworks of current track) > 0 then
                            return raw data of artwork 1 of current track
                        end if
                    end tell
                    """)
                    var error: NSDictionary?
                    let descriptor = script?.executeAndReturnError(&error)
                    guard let data = descriptor?.data, data.count <= 5_000_000 else {
                        continuation.resume(returning: (nil, nil))
                        return
                    }
                    if let cgThumb = Self.downscaledArtworkCGImage(from: data) {
                        continuation.resume(returning: (cgThumb, nil))
                        return
                    }
                    continuation.resume(returning: (nil, data))
                }
            }
            if cachedArtworkKey == key {
                if let cg = result.cgImage {
                    artworkImage = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                } else if let data = result.rawData {
                    artworkImage = NSImage(data: data)
                } else {
                    artworkImage = nil
                }
            }
        } else {
            artworkImage = nil
        }
    }

    private nonisolated static func downscaledArtworkCGImage(from data: Data, maxPixelSize: Int = 128) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func isAppRunning(_ bundleIdentifier: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleIdentifier }
    }

    private func bundleID(for source: MusicSource) -> String {
        switch source {
        case .spotify: return Self.spotifyBundleID
        case .appleMusic: return Self.appleMusicBundleID
        }
    }

    private func appleScriptAppName(for source: MusicSource) -> String {
        switch source {
        case .spotify: return "Spotify"
        case .appleMusic: return "Music"
        }
    }

    private func parseAppleScriptNumber(_ raw: String) -> Double {
        Double(raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private static func runAppleScript(_ source: String) async -> String? {
        await withCheckedContinuation { continuation in
            appleScriptQueue.async {
                guard let script = NSAppleScript(source: source) else {
                    continuation.resume(returning: nil)
                    return
                }
                var error: NSDictionary?
                let descriptor = script.executeAndReturnError(&error)
                if error != nil {
                    continuation.resume(returning: nil)
                    return
                }
                let raw = descriptor.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: raw ?? "")
            }
        }
    }
}
