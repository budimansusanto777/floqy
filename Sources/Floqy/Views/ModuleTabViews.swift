// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import EventKit
import SwiftUI

/// Shared card container with theme-matched surface and border contrast.
struct NotchCard<Content: View>: View {
    @Environment(\.notchThemePreset) private var themePreset
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let palette = NotchColors.palette(for: themePreset)
        content
            .padding(11)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.cardSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(palette.cardBorder, lineWidth: 1)
                    )
            )
    }
}

// MARK: - 1. Home Tab (Music + Calendar + Pomodoro/Todo Strip)

struct HomeTabView: View {
    @ObservedObject var manager: NotchManager
    @ObservedObject var music: MusicService
    @ObservedObject var calendar: CalendarService
    @ObservedObject var productivity: ProductivityService
    @ObservedObject var hardware: HardwareStatusService
    @ObservedObject var caffeine: CaffeineService

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM yyyy"
        return formatter
    }()

    private static let selectedDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, MMM d"
        return formatter
    }()

    var body: some View {
        switch manager.homeSubView {
        case .overview:
            overviewLayout
        case .calendar:
            calendarLayout
        }
    }

    private var overviewLayout: some View {
        HStack(spacing: 10) {
            musicCard

            VStack(spacing: 8) {
                calendarCard

                HStack(spacing: 6) {
                    pomodoroTile
                    caffeineTile
                    bluetoothTile
                    mirrorTile
                }
                .frame(height: 44)
            }
        }
    }

    private var calendarLayout: some View {
        HStack(spacing: 10) {
            monthGridCard
                .frame(width: 218)

            selectedDayMeetingsCard
        }
    }

    private var monthGridCard: some View {
        let cells = CalendarLogic.monthGridCells(for: calendar.displayedMonth)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

        return NotchCard {
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Text(Self.monthFormatter.string(from: calendar.displayedMonth))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)
                    Spacer()
                    Button {
                        calendar.changeDisplayedMonth(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .accessibilityLabel("Previous month")

                    Button {
                        calendar.changeDisplayedMonth(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .accessibilityLabel("Next month")
                }

                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(Array(["S", "M", "T", "W", "T", "F", "S"].enumerated()), id: \.offset) { _, label in
                        Text(label)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(height: 12)
                    }

                    ForEach(cells) { cell in
                        if let date = cell.date, let day = cell.dayNumber {
                            monthDayButton(date: date, day: day)
                        } else {
                            Color.clear.frame(height: 18)
                        }
                    }
                }
            }
        }
    }

    private func monthDayButton(date: Date, day: Int) -> some View {
        let isSelected = Calendar.current.isDate(date, inSameDayAs: calendar.selectedDate)
        let isToday = Calendar.current.isDateInToday(date)
        let hasEvents = calendar.hasEvents(on: date)

        return Button {
            calendar.selectDate(date)
        } label: {
            ZStack(alignment: .bottom) {
                Text("\(day)")
                    .font(.system(size: 10, weight: isSelected || isToday ? .bold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? NotchColors.notchBackground
                            : (isToday ? NotchColors.accentPrimary : NotchColors.textPrimary)
                    )
                    .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isSelected ? NotchColors.accentPrimary : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(isToday && !isSelected ? NotchColors.accentPrimary : Color.clear, lineWidth: 1)
                            )
                    )

                if hasEvents {
                    Circle()
                        .fill(isSelected ? NotchColors.notchBackground : NotchColors.accentPrimary)
                        .frame(width: 3, height: 3)
                        .padding(.bottom, 1)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Self.selectedDayFormatter.string(from: date))
    }

    private var selectedDayMeetingsCard: some View {
        let dayEvents = calendar.events(on: calendar.selectedDate)
        let isToday = Calendar.current.isDateInToday(calendar.selectedDate)
        let heading = (isToday ? "Today • " : "") + Self.selectedDayFormatter.string(from: calendar.selectedDate)

        return NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(heading)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    if calendarNeedsAuth {
                        EmptyView()
                    } else {
                        Text("\(dayEvents.count)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(NotchColors.textSecondary)
                    }
                    Button("Overview") {
                        manager.setHomeSubView(.overview)
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(NotchColors.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .accessibilityLabel("Back to Overview")
                    Button {
                        calendar.forceRefresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .accessibilityLabel("Refresh calendar")
                }

                if calendarNeedsAuth {
                    calendarAuthContent
                } else if dayEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No meetings scheduled.")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NotchColors.textPrimary)
                        Text("Select a date with a dot indicator on the calendar.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(NotchColors.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 5) {
                            ForEach(dayEvents) { event in
                                calendarMeetingRow(event, showCountdown: isToday || event.startDate > calendar.now)
                            }
                        }
                    }
                }
            }
        }
    }

    private func calendarMeetingRow(_ event: CalendarEventItem, showCountdown: Bool) -> some View {
        let countdown = CalendarLogic.formatCountdown(
            from: calendar.now,
            to: event.startDate,
            end: event.endDate
        )
        let badgeColor = countdown == "Now"
            ? NotchColors.statusHealthy
            : (event.startDate.timeIntervalSince(calendar.now) <= 15 * 60
                ? NotchColors.statusWarning
                : NotchColors.accentPrimary)

        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(event.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)
                        .lineLimit(1)

                    if showCountdown && event.endDate > calendar.now {
                        Text(countdown)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(badgeColor.opacity(0.16)))
                    }
                }
                Text(nextEventSubtitle(for: event))
                    .font(.system(size: 10))
                    .foregroundStyle(NotchColors.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let meetingURL = event.meetingURL {
                Button {
                    calendar.openMeeting(meetingURL)
                } label: {
                    Text("Join")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(NotchColors.accentForeground)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(NotchColors.accentPrimary))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(NotchColors.controlSubtle)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(NotchColors.cardBorder, lineWidth: 1)
                )
        )
    }

    private var musicCard: some View {
        NotchCard {
            if let track = music.track {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        artworkTile(image: music.artworkImage)

                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(NotchColors.textPrimary)
                                    .lineLimit(2)
                                Text(track.artist)
                                    .font(.system(size: 11))
                                    .foregroundStyle(NotchColors.textSecondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 2)

                            HStack(spacing: 6) {
                                Button {
                                    music.openPlayer(track.source)
                                } label: {
                                    HStack(spacing: 4) {
                                        if let icon = music.appIcon(for: track.source) {
                                            Image(nsImage: icon)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: 11, height: 11)
                                        } else {
                                            Circle()
                                                .fill(track.source == .spotify ? NotchColors.statusHealthy : NotchColors.statusAlert)
                                                .frame(width: 6, height: 6)
                                        }
                                        Text(track.source.rawValue)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(NotchColors.textSecondary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(NotchColors.controlSubtle)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6)
                                                    .stroke(NotchColors.cardBorder, lineWidth: 1)
                                            )
                                    )
                                }
                                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                                .accessibilityLabel("Open \(track.source.rawValue)")
                                .help("Open \(track.source.rawValue)")

                                Spacer(minLength: 4)

                                EqualizerBarsView(isPlaying: track.isPlaying)
                                    .frame(height: 12)
                            }
                        }
                        .frame(height: 68)
                    }

                    Spacer(minLength: 4)

                    VStack(spacing: 8) {
                        HStack(spacing: 7) {
                            Text(NowPlayingTrack.formatDuration(track.position))
                                .font(.system(size: 10, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(NotchColors.textSecondary)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(NotchColors.trackBackground)
                                        .frame(height: 5)
                                    Capsule()
                                        .fill(NotchColors.accentPrimary)
                                        .frame(width: max(4, geo.size.width * track.progress), height: 5)
                                }
                                .frame(height: 14)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 0)
                                        .onEnded { value in
                                            guard geo.size.width > 0 else { return }
                                            let fraction = value.location.x / geo.size.width
                                            music.seek(to: fraction)
                                        }
                                )
                            }
                            .frame(height: 14)
                            .accessibilityLabel("Track progress")

                            Text(NowPlayingTrack.formatDuration(track.duration))
                                .font(.system(size: 10, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(NotchColors.textSecondary)
                        }

                        HStack(spacing: 20) {
                            Button {
                                music.previousTrack()
                            } label: {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(NotchColors.textPrimary)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 8))
                            .accessibilityLabel("Previous track")

                            Button {
                                music.togglePlayPause()
                            } label: {
                                Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(NotchColors.notchBackground)
                                    .frame(width: 32, height: 32)
                                    .background(Circle().fill(NotchColors.textPrimary))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(track.isPlaying ? "Pause" : "Play")

                            Button {
                                music.nextTrack()
                            } label: {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(NotchColors.textPrimary)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 8))
                            .accessibilityLabel("Next track")
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Now Playing", systemImage: "music.note")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)

                    Text(musicEmptyHeadline)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(NotchColors.textPrimary)

                    Text(musicEmptyHelper)
                        .font(.system(size: 11))
                        .foregroundStyle(NotchColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 0)

                    if !music.installedSources.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(music.installedSources) { source in
                                musicLaunchButton(for: source)
                            }
                        }
                    }
                }
                .onAppear {
                    if music.installedSources.isEmpty {
                        music.refreshInstalledPlayers()
                    }
                }
            }
        }
    }

    private var musicEmptyHeadline: String {
        (!music.runningSources.isEmpty && !music.installedSources.isEmpty)
            ? "Player open, no track playing."
            : "No active playback."
    }

    private var musicEmptyHelper: String {
        if music.installedSources.isEmpty {
            return "Install Spotify or Apple Music to control playback here."
        }
        if music.installedSources.count > 1 {
            return music.runningSources.isEmpty
                ? "Open a player to control tracks from the notch."
                : "App is open with no track queued yet. Start playback to show controls."
        }
        let only = music.installedSources[0]
        return music.runningSources.contains(only)
            ? "\(only.rawValue) is open with no track queued yet. Start a track to show controls."
            : "Open \(only.rawValue) to control tracks from the notch."
    }

    private func musicLaunchButton(for source: MusicSource) -> some View {
        let isLaunching = music.launchingSource == source
        let title: String
        if isLaunching {
            title = "Opening…"
        } else if music.installedSources.count == 1 {
            title = "Open \(source.shortName)"
        } else {
            title = source.shortName
        }

        return Button {
            music.openPlayer(source)
        } label: {
            HStack(spacing: 5) {
                if let icon = music.appIcon(for: source) {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchColors.accentPrimary)
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NotchColors.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(NotchColors.controlSubtle)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(NotchColors.cardBorder, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 7))
        .disabled(music.launchingSource != nil)
        .accessibilityLabel("Open \(source.rawValue)")
    }

    @ViewBuilder
    private func artworkTile(image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 68, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(NotchColors.cardBorder, lineWidth: 1)
                )
        } else {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(NotchColors.controlSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(NotchColors.cardBorder, lineWidth: 1)
                )
                .frame(width: 68, height: 68)
                .overlay(
                    Image(systemName: "music.note")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(NotchColors.accentPrimary)
                )
        }
    }

    private var calendarNeedsAuth: Bool {
        calendar.authorizationStatus != .fullAccess
    }

    @ViewBuilder
    private var calendarAuthContent: some View {
        switch calendar.authorizationStatus {
        case .notDetermined:
            HStack {
                Label("Calendar", systemImage: "calendar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NotchColors.textPrimary)
                Spacer()
            }
            Text("Connect macOS Calendar to sync Google, iCloud, and Exchange.")
                .font(.system(size: 11))
                .foregroundStyle(NotchColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Button {
                    calendar.requestAccess()
                } label: {
                    Text("Connect")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchColors.notchBackground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(NotchColors.accentPrimary))
                }
                .buttonStyle(.plain)

                addAccountButton
            }

        case .denied, .restricted:
            Label("Calendar", systemImage: "calendar.badge.exclamationmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NotchColors.textPrimary)
            Text("Calendar access denied in System Settings.")
                .font(.system(size: 11))
                .foregroundStyle(NotchColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                calendar.openCalendarPrivacySettings()
            } label: {
                Text("Open Settings")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NotchColors.accentPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
            }
            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 7))

        default:
            EmptyView()
        }
    }

    private var calendarCard: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                if calendarNeedsAuth {
                    calendarAuthContent
                } else {
                    upcomingEventsContent
                }
            }
        }
    }

    @ViewBuilder
    private var upcomingEventsContent: some View {
        if let nextEvent = calendar.upcomingEvents.first {
            let countdown = CalendarLogic.formatCountdown(
                from: calendar.now,
                to: nextEvent.startDate,
                end: nextEvent.endDate
            )
            let badgeColor = countdown == "Now"
                ? NotchColors.statusHealthy
                : (nextEvent.startDate.timeIntervalSince(calendar.now) <= 15 * 60
                    ? NotchColors.statusWarning
                    : NotchColors.accentPrimary)

            HStack(spacing: 6) {
                Label("Calendar", systemImage: "calendar")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NotchColors.textSecondary)
                Spacer()
                Text(countdown)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(badgeColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(badgeColor.opacity(0.16)))
                Button {
                    manager.setHomeSubView(.calendar)
                } label: {
                    Text("Month")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(NotchColors.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Open Calendar view")
                Button {
                    calendar.forceRefresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(width: 20, height: 18)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Refresh calendar")
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nextEvent.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)
                        .lineLimit(1)
                    Text(nextEventSubtitle(for: nextEvent))
                        .font(.system(size: 10.5))
                        .foregroundStyle(NotchColors.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let meetingURL = nextEvent.meetingURL {
                    Button {
                        calendar.openMeeting(meetingURL)
                    } label: {
                        Text("Join")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NotchColors.accentForeground)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(NotchColors.accentPrimary))
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)

            if calendar.upcomingEvents.count > 1 {
                let second = calendar.upcomingEvents[1]
                Text("Next: \(second.timeRangeText) • \(second.title)")
                    .font(.system(size: 10))
                    .foregroundStyle(NotchColors.textSecondary)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 6) {
                Label("Calendar", systemImage: "calendar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(NotchColors.textPrimary)
                Spacer()
                Button {
                    manager.setHomeSubView(.calendar)
                } label: {
                    Text("Month")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(NotchColors.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Open Calendar view")
                Button {
                    calendar.forceRefresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(width: 20, height: 18)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Refresh calendar")
            }
            Text("No upcoming events in the next 7 days. Link Google or Exchange in System Settings.")
                .font(.system(size: 11))
                .foregroundStyle(NotchColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            addAccountButton
        }
    }

    private var addAccountButton: some View {
        Button {
            calendar.openInternetAccountsSettings()
        } label: {
            HStack(spacing: 4) {
                Text("Add Account")
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(NotchColors.textPrimary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
        }
        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 7))
        .help("Open System Settings > Internet Accounts")
    }

    private func nextEventSubtitle(for event: CalendarEventItem) -> String {
        if let provider = event.meetingProvider {
            return "\(event.timeRangeText) • \(provider)"
        }
        return event.timeRangeText
    }

    private var pomodoroTile: some View {
        stackedQuickTile(
            title: productivity.pomodoro.formattedTime,
            icon: productivity.pomodoro.isRunning ? "pause.fill" : "timer",
            iconColor: NotchColors.focusAccent,
            monospaced: true
        ) {
            productivity.togglePomodoro()
        }
        .accessibilityLabel(productivity.pomodoro.isRunning ? "Pause Pomodoro" : "Start Pomodoro")
    }

    private var caffeineTile: some View {
        let isActive = caffeine.isActive
        let accent = isActive ? NotchColors.focusAccent : NotchColors.textSecondary
        return stackedQuickTile(
            title: caffeine.badgeText,
            icon: isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
            iconColor: accent,
            titleColor: accent,
            monospaced: true,
            isHighlighted: isActive
        ) {
            if isActive {
                manager.deactivateCaffeine()
            } else {
                NotchPopupMenu.show(
                    items: CaffeineDuration.allCases.map { ($0.title, $0) },
                    selected: caffeine.activeDuration
                ) { chosen in
                    manager.activateCaffeine(chosen)
                }
            }
        }
        .contextMenu {
            ForEach(CaffeineDuration.allCases) { duration in
                Button(duration.title) {
                    manager.activateCaffeine(duration)
                }
            }
            if isActive {
                Divider()
                Button("Turn Off") {
                    manager.deactivateCaffeine()
                }
            }
        }
        .accessibilityLabel(isActive ? "Keep Awake active, \(caffeine.badgeText). Click to turn off." : "Keep Awake off. Click to choose duration.")
        .help(isActive ? "Keep Awake ON (\(caffeine.badgeText)) · Click to turn off" : "Keep Awake · Click to choose duration")
    }

    private var bluetoothTile: some View {
        let isEnabled = hardware.isBluetoothPoweredOn
        let devices = hardware.bluetoothDevices
        let activeHeadphone = hardware.headphones
        let title = HardwareStatusLogic.bluetoothTileBadgeText(
            isBluetoothEnabled: isEnabled,
            devices: devices,
            activeHeadphone: activeHeadphone
        )
        let icon = HardwareStatusLogic.bluetoothTileSymbol(
            isBluetoothEnabled: isEnabled,
            devices: devices,
            activeHeadphone: activeHeadphone
        )
        let activePercent = activeHeadphone?.batteryPercent
            ?? devices.first(where: { $0.isConnected && $0.battery.badgePercent != nil })?.battery.badgePercent
        let isConnected = isEnabled && (activeHeadphone != nil || devices.contains(where: { $0.isConnected }))

        let tint: Color = {
            guard isEnabled else { return NotchColors.statusAlert }
            if let pct = activePercent {
                if pct <= HardwareStatusLogic.lowBatteryCriticalThreshold { return NotchColors.statusAlert }
                if pct <= HardwareStatusLogic.lowBatteryWarningThreshold { return NotchColors.statusWarning }
                return NotchColors.statusHealthy
            }
            return isConnected ? NotchColors.accentPrimary : NotchColors.textSecondary
        }()

        return stackedQuickTile(
            title: title,
            icon: icon,
            iconColor: tint,
            titleColor: isConnected || !isEnabled ? tint : NotchColors.textPrimary,
            monospaced: true,
            isHighlighted: isConnected,
            highlightColor: NotchColors.accentPrimary
        ) {
            manager.showBluetoothQuickMenu()
        }
        .accessibilityLabel("Bluetooth & Battery: \(title). Click to connect or view battery.")
        .help("Bluetooth Quick Connect & Battery Glance (\(title))")
    }

    private var mirrorTile: some View {
        stackedQuickTile(
            title: "Mirror",
            icon: "camera.fill",
            iconColor: NotchColors.accentPrimary
        ) {
            manager.openCameraMirror()
        }
        .accessibilityLabel("Camera Mirror")
        .help("Camera Mirror")
    }

    private func stackedQuickTile(
        title: String,
        icon: String,
        iconColor: Color,
        titleColor: Color = NotchColors.textPrimary,
        monospaced: Bool = false,
        isHighlighted: Bool = false,
        highlightColor: Color = NotchColors.focusAccent,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if icon == HardwareStatusLogic.bluetoothSymbolToken {
                    BluetoothSymbolShape()
                        .stroke(iconColor, style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
                        .frame(width: 12, height: 12)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(iconColor)
                }
                Text(title)
                    .font(.system(size: 10, weight: .semibold, design: monospaced ? .monospaced : .default))
                    .monospacedDigit()
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isHighlighted ? highlightColor.opacity(0.16) : NotchColors.cardSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                isHighlighted ? highlightColor.opacity(0.75) : NotchColors.cardBorder,
                                lineWidth: 1
                            )
                    )
            )
        }
        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 10))
    }
}

// MARK: - 2. Files Smart Tray Tab

struct FilesTabView: View {
    @Environment(\.notchThemePreset) private var themePreset
    @ObservedObject var manager: NotchManager
    @ObservedObject var filesTray: FilesTrayService
    @State private var editingItemID: UUID?
    @State private var renameDraft: String = ""
    @FocusState private var isRenameFocused: Bool

    var body: some View {
        let palette = NotchColors.palette(for: themePreset)

        NotchCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Label(
                        filesTray.items.isEmpty ? "Shelf" : "Shelf (\(filesTray.items.count))",
                        systemImage: "tray.and.arrow.down.fill"
                    )
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)

                    Spacer()

                    if !filesTray.items.isEmpty {
                        Button("Clear All") {
                            filesTray.clearAll()
                        }
                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)

                        Button {
                            openFilePicker()
                        } label: {
                            Label("Add", systemImage: "plus")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.accentPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                        }
                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                    } else {
                        Button {
                            openFilePicker()
                        } label: {
                            Label("Browse", systemImage: "plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.accentForeground)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(palette.accentPrimary)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if filesTray.items.isEmpty {
                    Button {
                        openFilePicker()
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Text("Drop files onto the notch")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.textPrimary)
                            Text("Auto-catches screenshots · Drag cards out · AirDrop · Compress · OCR")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(palette.controlSubtle)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            palette.controlBorder.opacity(0.75),
                                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                                        )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 7) {
                            ForEach(filesTray.items) { item in
                                stripCard(item, palette: palette)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .frame(maxHeight: .infinity)

                    if let selected = filesTray.selectedItem {
                        commandDock(for: selected, palette: palette)
                    }
                }
            }
        }
        .onChange(of: filesTray.selectedID) { _, newID in
            if let editingItemID, editingItemID != newID {
                cancelRename()
            }
        }
        .onDisappear {
            if editingItemID != nil {
                cancelRename()
            }
        }
    }

    private func openFilePicker() {
        manager.setPresentingFilePicker(true)
        filesTray.pickFilesFromPanel { count in
            manager.setPresentingFilePicker(false)
            if count > 0 {
                manager.showToast(count == 1 ? "Added 1 file" : "Added \(count) files")
            }
        }
    }

    private func stripCard(_ item: StagedFileItem, palette: NotchPalette) -> some View {
        let isSelected = filesTray.selectedItem?.id == item.id

        return VStack(alignment: .leading, spacing: 5) {
            previewBox(for: item, palette: palette)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(item.formattedSize)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(6)
        .frame(width: 118, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? palette.controlSelected : palette.controlSubtle)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(isSelected ? palette.accentPrimary : palette.cardBorder, lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onAppear {
            if item.kind == .image {
                filesTray.ensureThumbnail(for: item)
            }
        }
        .onTapGesture {
            filesTray.selectedID = item.id
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button {
                filesTray.selectedID = item.id
                startRename(item)
            } label: {
                Label("Rename…", systemImage: "pencil")
            }

            Button {
                filesTray.remove(item.id)
            } label: {
                Label("Remove from Shelf", systemImage: "xmark.circle")
            }

            Divider()

            Button(role: .destructive) {
                trashItem(item)
            } label: {
                Label("Move to Trash", systemImage: "trash")
            }
        }
    }

    private func previewBox(for item: StagedFileItem, palette: NotchPalette) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                if item.kind == .image, let thumb = filesTray.thumbnail(for: item.id) {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: symbolName(for: item.kind))
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(symbolColor(for: item.kind, palette: palette))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(height: 50)
            .background(palette.controlSurface)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.cardBorder, lineWidth: 1)
            )

            Text(item.kind.rawValue)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(palette.notchBackground.opacity(0.9))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(palette.cardBorder, lineWidth: 0.75)
                        )
                )
                .padding(4)
        }
    }

    private func commandDock(for selected: StagedFileItem, palette: NotchPalette) -> some View {
        let isEditing = editingItemID == selected.id

        return HStack(spacing: 6) {
            Text(selected.kind.rawValue)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.accentForeground)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(palette.accentPrimary))

            if isEditing {
                TextField("File name", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .focused($isRenameFocused)
                    .onSubmit {
                        commitRename(selected)
                    }
                    .onKeyPress(.escape) {
                        cancelRename()
                        return .handled
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(palette.notchBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(palette.accentPrimary, lineWidth: 1)
                            )
                    )

                if !selected.url.pathExtension.isEmpty {
                    Text(".\(selected.url.pathExtension)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize()
                }

                Button {
                    commitRename(selected)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.statusHealthy)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Save file name")

                Button {
                    cancelRename()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Cancel rename")
            } else {
                Text(selected.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)

                Text(selected.formattedSize)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .fixedSize()

                Button {
                    startRename(selected)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .disabled(filesTray.isProcessing)
                .help("Rename file")
                .accessibilityLabel("Rename \(selected.name)")

                Spacer(minLength: 4)

                if filesTray.isProcessing {
                    ProgressView()
                        .controlSize(.small)
                }

                Button("AirDrop") {
                    manager.showToast(filesTray.shareViaAirDrop(selected))
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(palette.accentForeground)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.accentPrimary))

                Button("Compress") {
                    Task {
                        let message = await filesTray.compress(selected)
                        manager.showToast(message)
                    }
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(selected.supportsCompression ? palette.textPrimary : palette.textSecondary.opacity(0.5))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .disabled(!selected.supportsCompression || filesTray.isProcessing)

                Button("OCR") {
                    Task {
                        let result = await filesTray.extractOCRText(selected)
                        switch result {
                        case .success:
                            manager.showToast("OCR text copied to clipboard")
                        case .failure(let error):
                            manager.showToast(error.localizedDescription)
                        }
                    }
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(selected.supportsOCR ? palette.textPrimary : palette.textSecondary.opacity(0.5))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .disabled(!selected.supportsOCR || filesTray.isProcessing)

                Button {
                    trashItem(selected)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.statusAlert)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .disabled(filesTray.isProcessing)
                .help("Move to Trash")
                .accessibilityLabel("Move \(selected.name) to Trash")

                Button {
                    filesTray.remove(selected.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .help("Remove from Shelf")
                .accessibilityLabel("Remove \(selected.name) from Shelf")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.controlSubtle)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(isEditing ? palette.accentPrimary : palette.cardBorder, lineWidth: 1)
                )
        )
    }

    private func startRename(_ item: StagedFileItem) {
        editingItemID = item.id
        renameDraft = item.baseName
        manager.beginTextInput()
        DispatchQueue.main.async {
            isRenameFocused = true
        }
    }

    private func commitRename(_ item: StagedFileItem) {
        let draft = renameDraft
        cancelRename()
        switch filesTray.rename(item, toBaseName: draft) {
        case .success(let updated):
            if updated.name != item.name {
                manager.showToast("Renamed to \(updated.name)")
            }
        case .failure(let error):
            manager.showToast(error.localizedDescription)
        }
    }

    private func cancelRename() {
        editingItemID = nil
        renameDraft = ""
        isRenameFocused = false
        manager.endTextInput()
    }

    private func trashItem(_ item: StagedFileItem) {
        if editingItemID == item.id {
            cancelRename()
        }
        switch filesTray.moveToTrash(item) {
        case .success(let message):
            manager.showToast(message)
        case .failure(let error):
            manager.showToast(error.localizedDescription)
        }
    }

    private func symbolName(for kind: TrayFileKind) -> String {
        switch kind {
        case .image: return "photo"
        case .pdf: return "doc.richtext"
        case .video: return "film"
        case .audio: return "waveform"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .document: return "doc.text"
        case .other: return "doc"
        }
    }

    private func symbolColor(for kind: TrayFileKind, palette: NotchPalette) -> Color {
        switch kind {
        case .pdf: return palette.statusAlert
        case .code, .image: return palette.accentPrimary
        case .video, .audio: return palette.focusAccent
        case .document, .other: return palette.textSecondary
        }
    }
}

// MARK: - 3. Focus Tab (Warm Amber Pomodoro + Switchable To-do / Quick Notes)

private enum FocusRightPane {
    case todo
    case notes
}

struct NotesTabView: View {
    @ObservedObject var manager: NotchManager
    @ObservedObject var obsidian: ObsidianService
    @ObservedObject var productivity: ProductivityService

    @State private var rightPane: FocusRightPane = .todo
    @State private var noteDraft = ""
    @State private var selectedTags: [String] = []
    @State private var isEditingNote = false
    @FocusState private var isNoteFieldFocused: Bool

    @State private var isAddingTodo = false
    @State private var newTodoText = ""
    @FocusState private var isTodoFieldFocused: Bool

    @State private var isEditingTimer = false
    @State private var timerMinutesDraft = ""
    @State private var dragBaseMinutes: Int?
    @FocusState private var isTimerFieldFocused: Bool

    private let quickTags = ["#floqy", "#idea", "#dev"]

    private static let finishTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        HStack(spacing: 10) {
            focusTimerCard
            todoAndNotesCard
        }
        .onDisappear {
            if isAddingTodo {
                cancelNewTodo()
            }
            if isEditingTimer {
                cancelTimerEdit()
            }
            if isEditingNote {
                endNoteEdit()
            }
        }
    }

    private var focusTimerCard: some View {
        let elapsedFraction = max(0.0, min(1.0, 1.0 - productivity.pomodoro.remainingProgress))
        let finishDate = Date().addingTimeInterval(TimeInterval(productivity.pomodoro.remainingSeconds))
        let currentRound = productivity.currentRoundNumber

        return NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Focus · Session \(currentRound) of 4")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(NotchColors.textSecondary)

                        timerDisplayControl

                        HStack(spacing: 4) {
                            Text(Self.finishTimeFormatter.string(from: finishDate))
                                .foregroundStyle(NotchColors.textSecondary)
                            Text("until done")
                                .fontWeight(.semibold)
                                .foregroundStyle(NotchColors.focusAccent)
                        }
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        Button(productivity.pomodoro.isRunning ? "Pause" : "Start") {
                            if isEditingTimer {
                                commitTimerEdit()
                            }
                            productivity.togglePomodoro()
                        }
                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 7))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(NotchColors.focusAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)

                        Button {
                            if isEditingTimer {
                                cancelTimerEdit()
                            }
                            productivity.resetPomodoro()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(NotchColors.textSecondary)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                        .accessibilityLabel("Reset Focus Timer")
                    }
                }

                Spacer(minLength: 0)

                HStack {
                    ForEach(1...4, id: \.self) { step in
                        roundNode(label: "\(step)", isDone: step < currentRound, isActive: step == currentRound)
                        Spacer()
                    }
                    roundNode(label: "Long", isDone: false, isActive: false)
                }
                .padding(.horizontal, 4)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(NotchColors.trackBackground)
                        Capsule()
                            .fill(NotchColors.focusAccent)
                            .frame(width: max(4, geo.size.width * elapsedFraction))
                    }
                }
                .frame(height: 4)
            }
        }
    }

    private func roundNode(label: String, isDone: Bool, isActive: Bool) -> some View {
        VStack(spacing: 4) {
            Circle()
                .fill(isDone ? NotchColors.focusAccent : (isActive ? NotchColors.textPrimary : NotchColors.controlBorder.opacity(0.75)))
                .frame(width: isActive ? 9 : 7, height: isActive ? 9 : 7)
                .overlay(
                    Circle()
                        .stroke(isActive ? NotchColors.focusAccent : Color.clear, lineWidth: 2)
                )
            Text(label)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(NotchColors.textSecondary)
        }
    }

    private var todoAndNotesCard: some View {
        let doneCount = productivity.todos.filter(\.isDone).count

        return NotchCard {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    HStack(spacing: 2) {
                        paneSwitchButton("To-do (\(doneCount)/\(productivity.todos.count))", pane: .todo)
                        paneSwitchButton("Notes", pane: .notes)
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 7).fill(NotchColors.controlSurface))

                    Spacer(minLength: 4)

                    if rightPane == .todo {
                        if !isAddingTodo {
                            Button {
                                if isEditingTimer { cancelTimerEdit() }
                                if isEditingNote { endNoteEdit() }
                                isAddingTodo = true
                                manager.beginTextInput()
                                isTodoFieldFocused = true
                            } label: {
                                Label("Add", systemImage: "plus")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(NotchColors.textPrimary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                            }
                            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                        }
                    } else {
                        notesFolderMenus
                    }
                }

                if rightPane == .todo {
                    todoListContent
                } else {
                    quickNotesContent
                }
            }
        }
    }

    private func paneSwitchButton(_ title: String, pane: FocusRightPane) -> some View {
        let isSelected = rightPane == pane
        return Button {
            if pane == .todo && isEditingNote {
                endNoteEdit()
            } else if pane == .notes && isAddingTodo {
                cancelNewTodo()
            }
            rightPane = pane
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? NotchColors.textPrimary : NotchColors.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(isSelected ? NotchColors.controlSelected : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var todoListContent: some View {
        if isAddingTodo {
            HStack(spacing: 5) {
                TextField("New task…", text: $newTodoText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(NotchColors.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(NotchColors.controlSurface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(NotchColors.accentPrimary, lineWidth: 1)
                            )
                    )
                    .focused($isTodoFieldFocused)
                    .onSubmit {
                        commitNewTodo()
                    }

                Button {
                    cancelNewTodo()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                .accessibilityLabel("Cancel new task")
            }
        }

        if productivity.todos.isEmpty {
            Text("No tasks yet.")
                .font(.system(size: 11))
                .foregroundStyle(NotchColors.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(productivity.todos) { item in
                        HStack(spacing: 7) {
                            Button {
                                productivity.toggleTodo(id: item.id)
                            } label: {
                                HStack(spacing: 7) {
                                    ZStack {
                                        Circle()
                                            .stroke(
                                                item.isDone ? NotchColors.statusHealthy : NotchColors.controlBorder,
                                                lineWidth: 1.5
                                            )
                                            .background(
                                                Circle().fill(item.isDone ? NotchColors.statusHealthy : Color.clear)
                                            )
                                        if item.isDone {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 8, weight: .bold))
                                                .foregroundStyle(NotchColors.notchBackground)
                                        }
                                    }
                                    .frame(width: 14, height: 14)

                                    Text(item.title)
                                        .font(.system(size: 11))
                                        .strikethrough(item.isDone)
                                        .foregroundStyle(item.isDone ? NotchColors.textSecondary : NotchColors.textPrimary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.isDone ? "Mark \(item.title) incomplete" : "Mark \(item.title) complete")

                            Spacer(minLength: 2)

                            Button {
                                productivity.deleteTodo(id: item.id)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(NotchColors.textSecondary)
                                    .frame(width: 16, height: 16)
                            }
                            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 4))
                            .accessibilityLabel("Delete \(item.title)")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(item.isDone ? NotchColors.statusHealthy.opacity(0.14) : NotchColors.controlSurface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(
                                            item.isDone ? NotchColors.statusHealthy.opacity(0.24) : NotchColors.cardBorder,
                                            lineWidth: 1
                                        )
                                )
                        )
                    }
                }
            }
        }
    }

    private var notesFolderMenus: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(ObsidianNoteTarget.allCases) { target in
                    Button(target.rawValue) {
                        obsidian.target = target
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(obsidian.target.rawValue)
                        .font(.system(size: 10, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                }
                .foregroundStyle(NotchColors.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(NotchColors.controlSurface)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(NotchColors.cardBorder, lineWidth: 1))
                )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Button("Open Folder") {
                    obsidian.openActiveNotesFolder()
                }
                Button("Choose Folder…") {
                    if isEditingNote {
                        endNoteEdit()
                    }
                    manager.setPresentingFilePicker(true)
                    obsidian.chooseVaultFolder {
                        manager.setPresentingFilePicker(false)
                    }
                }
                if obsidian.isVaultConfigured {
                    Divider()
                    Button("Use Default Folder") {
                        obsidian.disconnectVault()
                    }
                }
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotchColors.textSecondary)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(NotchColors.controlSurface)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(NotchColors.cardBorder, lineWidth: 1))
                    )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Notes folder options")
            .help("Notes folder: \(obsidian.storageLabel)")
        }
    }

    @ViewBuilder
    private var quickNotesContent: some View {
        if isEditingNote {
            TextField("Write a quick note…", text: $noteDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(NotchColors.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(NotchColors.controlSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(NotchColors.accentPrimary, lineWidth: 1)
                        )
                )
                .focused($isNoteFieldFocused)
                .onSubmit {
                    appendObsidianNote()
                }
                .onKeyPress(.escape) {
                    endNoteEdit()
                    return .handled
                }
        } else {
            Button {
                beginNoteEdit()
            } label: {
                Text(noteDraft.isEmpty ? "Click to write a note for \(obsidian.target.rawValue)…" : noteDraft)
                    .font(.system(size: 11))
                    .foregroundStyle(noteDraft.isEmpty ? NotchColors.textSecondary : NotchColors.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(NotchColors.controlSubtle)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(NotchColors.cardBorder, lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(.plain)
        }

        HStack(spacing: 4) {
            ForEach(quickTags, id: \.self) { tag in
                let isActive = selectedTags.contains(tag)
                Button(tag) {
                    toggleTag(tag)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5, isSelected: isActive))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(isActive ? NotchColors.textPrimary : NotchColors.textSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
            }

            Spacer(minLength: 4)

            Button("Save") {
                appendObsidianNote()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(NotchColors.notchBackground)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(NotchColors.accentPrimary))
        }

        if let error = obsidian.lastError {
            Text(error)
                .font(.system(size: 10))
                .foregroundStyle(NotchColors.statusAlert)
                .lineLimit(1)
        } else if let saved = obsidian.lastSavedSummary {
            Text(saved)
                .font(.system(size: 10))
                .foregroundStyle(NotchColors.statusHealthy)
                .lineLimit(1)
        } else if let latest = obsidian.recentNotes.first {
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(latest, forType: .string)
                manager.showToast("Copied latest note")
            } label: {
                Text(latest)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchColors.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .help("Click to copy latest note")
        }
    }

    @ViewBuilder
    private var timerDisplayControl: some View {
        if isEditingTimer {
            HStack(spacing: 4) {
                TextField("25", text: $timerMinutesDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(NotchColors.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(width: 54)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(NotchColors.controlSurface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(NotchColors.focusAccent, lineWidth: 1)
                            )
                    )
                    .focused($isTimerFieldFocused)
                    .onSubmit {
                        commitTimerEdit()
                    }
                    .onKeyPress(.escape) {
                        cancelTimerEdit()
                        return .handled
                    }

                Text("min")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(NotchColors.textSecondary)
            }
        } else if !productivity.pomodoro.isRunning {
            Button {
                startTimerEdit()
            } label: {
                Text(productivity.pomodoro.formattedTime)
                    .font(.system(size: 26, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(NotchColors.textPrimary)
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let base = dragBaseMinutes ?? productivity.pomodoro.durationMinutes
                        if dragBaseMinutes == nil {
                            dragBaseMinutes = base
                        }
                        let deltaMinutes = -Int(value.translation.height / 6)
                        productivity.setPomodoroDuration(minutes: base + deltaMinutes)
                    }
                    .onEnded { _ in
                        dragBaseMinutes = nil
                    }
            )
            .accessibilityLabel("Adjust focus duration, \(productivity.pomodoro.durationMinutes) minutes")
            .help("Click to type minutes or drag up/down to adjust")
        } else {
            Text(productivity.pomodoro.formattedTime)
                .font(.system(size: 26, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(NotchColors.focusAccent)
        }
    }

    private func beginNoteEdit() {
        if isAddingTodo { cancelNewTodo() }
        if isEditingTimer { cancelTimerEdit() }
        obsidian.clearTransientFeedback()
        isEditingNote = true
        manager.beginTextInput()
        isNoteFieldFocused = true
    }

    private func endNoteEdit() {
        isEditingNote = false
        isNoteFieldFocused = false
        manager.endTextInput()
    }

    private func toggleTag(_ tag: String) {
        if let index = selectedTags.firstIndex(of: tag) {
            selectedTags.remove(at: index)
        } else {
            selectedTags.append(tag)
        }
    }

    private func appendObsidianNote() {
        let body = noteDraft
        let tags = selectedTags
        guard obsidian.appendNote(body: body, tags: tags) else { return }
        // Resign key focus before clearing bindings so AppKit's field editor never writes the old text back.
        endNoteEdit()
        noteDraft = ""
        selectedTags.removeAll()
        manager.showToast("Saved to \(obsidian.isVaultConfigured ? obsidian.storageLabel : "Notes")")
    }

    private func startTimerEdit() {
        if isAddingTodo { cancelNewTodo() }
        if isEditingNote { endNoteEdit() }
        timerMinutesDraft = "\(productivity.pomodoro.durationMinutes)"
        isEditingTimer = true
        manager.beginTextInput()
        isTimerFieldFocused = true
    }

    private func commitTimerEdit() {
        if let minutes = Int(timerMinutesDraft.trimmingCharacters(in: .whitespaces)) {
            productivity.setPomodoroDuration(minutes: minutes)
        }
        isEditingTimer = false
        isTimerFieldFocused = false
        manager.endTextInput()
    }

    private func cancelTimerEdit() {
        timerMinutesDraft = ""
        isEditingTimer = false
        isTimerFieldFocused = false
        manager.endTextInput()
    }

    private func commitNewTodo() {
        let title = newTodoText
        isAddingTodo = false
        isTodoFieldFocused = false
        manager.endTextInput()
        newTodoText = ""
        productivity.addTodo(title)
    }

    private func cancelNewTodo() {
        newTodoText = ""
        isAddingTodo = false
        isTodoFieldFocused = false
        manager.endTextInput()
    }
}

// MARK: - 4. Copy (Clipboard Manager) Tab

struct ClipboardTabView: View {
    @ObservedObject var manager: NotchManager
    @ObservedObject var clipboard: ClipboardService

    @State private var isSearching = false
    @FocusState private var isSearchFieldFocused: Bool

    var body: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    if isSearching || !clipboard.searchQuery.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 10.5))
                                .foregroundStyle(NotchColors.textSecondary)

                            TextField("Search clipboard…", text: $clipboard.searchQuery)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11))
                                .foregroundStyle(NotchColors.textPrimary)
                                .focused($isSearchFieldFocused)
                                .onKeyPress(.escape) {
                                    stopSearch(clearQuery: true)
                                    return .handled
                                }

                            Button {
                                stopSearch(clearQuery: true)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(NotchColors.textSecondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(NotchColors.controlSurface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(isSearching ? NotchColors.accentPrimary : NotchColors.cardBorder, lineWidth: 1)
                                )
                        )
                    } else {
                        Button {
                            startSearch()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 10.5))
                                Text("Search clipboard…")
                                    .font(.system(size: 11))
                            }
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(NotchColors.controlSubtle)
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(NotchColors.cardBorder, lineWidth: 1))
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if clipboard.hasUnpinnedEntries {
                        Button("Clear") {
                            clipboard.clearUnpinned()
                        }
                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(NotchColors.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                    }
                }

                let visibleEntries = clipboard.filteredEntries
                if visibleEntries.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(clipboard.entries.isEmpty ? "Clipboard history is empty." : "No matching items.")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NotchColors.textPrimary)
                        Text(clipboard.entries.isEmpty ? "Copy text, code, links, or images anywhere on your Mac to capture them here." : "Try a different search term.")
                            .font(.system(size: 11))
                            .foregroundStyle(NotchColors.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 5) {
                            ForEach(visibleEntries) { entry in
                                clipboardRow(entry)
                            }
                        }
                    }
                }
            }
        }
        .onDisappear {
            if isSearching {
                stopSearch(clearQuery: false)
            }
        }
    }

    private func clipboardRow(_ entry: ClipboardEntry) -> some View {
        HStack(spacing: 8) {
            Button {
                clipboard.copyToPasteboard(entry)
                manager.showToast("Copied to clipboard")
            } label: {
                HStack(spacing: 7) {
                    Text(entry.kind.rawValue)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(NotchColors.accentForeground)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(NotchColors.accentPrimary))

                    if let data = entry.imageData, let nsImage = NSImage(data: data) {
                        Image(nsImage: nsImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 20, height: 20)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }

                    Text(entry.textContent.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 11, design: entry.kind == .code ? .monospaced : .default))
                        .foregroundStyle(NotchColors.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                clipboard.togglePin(entry.id)
            } label: {
                Image(systemName: entry.isPinned ? "star.fill" : "star")
                    .font(.system(size: 10.5))
                    .foregroundStyle(entry.isPinned ? NotchColors.statusWarning : NotchColors.textSecondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
            .accessibilityLabel(entry.isPinned ? "Unpin clipboard item" : "Pin clipboard item")

            Button {
                clipboard.delete(entry.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(NotchColors.textSecondary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
            .accessibilityLabel("Delete clipboard item")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(NotchColors.controlSubtle)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(NotchColors.cardBorder, lineWidth: 1))
        )
    }

    private func startSearch() {
        isSearching = true
        manager.beginTextInput()
        isSearchFieldFocused = true
    }

    private func stopSearch(clearQuery: Bool) {
        if clearQuery {
            clipboard.searchQuery = ""
        }
        isSearching = false
        isSearchFieldFocused = false
        manager.endTextInput()
    }
}

// MARK: - 5. AI Agent & Terminal Tab

struct AITabView: View {
    @ObservedObject var manager: NotchManager
    @ObservedObject var ai: AIService
    @ObservedObject var terminal: TerminalService

    @State private var editingSessionID: String?
    @State private var renameDraft: String = ""
    @FocusState private var isRenameFocused: Bool

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        HStack(spacing: 10) {
            activityCard
            terminalsCard
        }
        .onAppear {
            ai.syncDayIfNeeded()
            ai.refreshClaudeLocalUsage()
            terminal.refresh()
        }
        .onDisappear {
            if editingSessionID != nil {
                cancelRename()
            }
        }
    }

    private var activityCard: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label("AI Activity", systemImage: "command")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)

                    Spacer(minLength: 4)

                    let activeNames = ai.activeSessions.map(\.agent.shortName).joined(separator: " + ")
                    Text(activeNames.isEmpty ? "Idle" : "\(activeNames) Working")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(!ai.activeSessions.isEmpty ? NotchColors.accentPrimary : NotchColors.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(
                                !ai.activeSessions.isEmpty
                                    ? NotchColors.accentPrimary.opacity(0.16)
                                    : NotchColors.controlSurface
                            )
                        )

                    Button("Hooks") {
                        manager.onOpenFullSettings?()
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(NotchColors.textSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .help("Configure AI agent hooks in Settings")
                }

                HStack(spacing: 5) {
                    counterTile(title: "Antigravity", count: ai.todayCount(for: .antigravity))
                    counterTile(title: "Gemini", count: ai.todayCount(for: .geminiCLI))
                    counterTile(title: "Claude", count: ai.todayCount(for: .claudeCode))
                }

                if let usage = ai.claudeUsageToday {
                    HStack {
                        Text("Claude Code today")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(NotchColors.statusWarning)
                        Spacer()
                        Text("\(LocalTokenUsageSummary.formatTokens(usage.totalTokens)) tok • \(LocalTokenUsageSummary.formatUSD(usage.estimatedCostUSD))")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(NotchColors.statusWarning)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(NotchColors.statusWarning.opacity(0.1))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(NotchColors.statusWarning.opacity(0.25), lineWidth: 1))
                    )
                }

                Divider().overlay(NotchColors.cardBorder)

                if ai.recentCompletions.isEmpty {
                    Text("Connect a hook in Settings to receive completion alerts.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(ai.recentCompletions) { record in
                                HStack(spacing: 6) {
                                    Text(record.agent.displayName)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(accentColor(for: record.agent))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(RoundedRectangle(cornerRadius: 4).fill(accentColor(for: record.agent).opacity(0.14)))

                                    Text(Self.timeFormatter.string(from: record.completedAt))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(NotchColors.textSecondary)

                                    Spacer(minLength: 4)

                                    Button("Open") {
                                        ai.openAgentApp(record.agent)
                                    }
                                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(NotchColors.textPrimary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var terminalsCard: some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label("Terminals", systemImage: "terminal")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)

                    if !terminal.sessions.isEmpty {
                        Text("\(terminal.sessions.count)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(NotchColors.textSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(NotchColors.controlSurface))
                    }

                    Spacer(minLength: 4)

                    Button {
                        terminal.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .accessibilityLabel("Refresh terminals")

                    Button {
                        terminal.createNewWindow()
                    } label: {
                        Text("+ New")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(NotchColors.accentForeground)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(NotchColors.accentPrimary))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("New Terminal window")
                }

                Divider().overlay(NotchColors.cardBorder)

                if terminal.permissionDenied {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Automation access required for Terminal.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NotchColors.textPrimary)
                        Button {
                            terminal.openAutomationPrivacySettings()
                        } label: {
                            Text("Open Settings")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(NotchColors.accentPrimary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(NotchColors.accentPrimary.opacity(0.14))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else if terminal.sessions.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No open terminals.")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(NotchColors.textPrimary)
                        Text("Open a Terminal window to rename and jump to it here.")
                            .font(.system(size: 10))
                            .foregroundStyle(NotchColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            terminal.createNewWindow()
                        } label: {
                            Text("New Terminal")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(NotchColors.accentForeground)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 6).fill(NotchColors.accentPrimary))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 5) {
                            ForEach(terminal.sessions) { session in
                                terminalRow(session)
                            }
                        }
                    }
                }
            }
        }
    }

    private func terminalRow(_ session: TerminalSessionItem) -> some View {
        let isEditing = editingSessionID == session.id

        return HStack(spacing: 6) {
            Circle()
                .fill(session.isBusy ? NotchColors.statusHealthy : NotchColors.textSecondary.opacity(0.45))
                .frame(width: 6, height: 6)

            if isEditing {
                TextField("Terminal name", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchColors.textPrimary)
                    .focused($isRenameFocused)
                    .onSubmit {
                        commitRename(session)
                    }
                    .onKeyPress(.escape) {
                        cancelRename()
                        return .handled
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(NotchColors.notchBackground)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(NotchColors.accentPrimary, lineWidth: 1))
                    )

                Button {
                    commitRename(session)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(NotchColors.statusHealthy)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Save terminal name")

                Button {
                    cancelRename()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Cancel rename")
            } else {
                Button {
                    terminal.focus(session)
                    manager.collapse()
                } label: {
                    HStack(spacing: 6) {
                        Text(session.displayName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NotchColors.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text(session.activeProcessLabel)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(NotchColors.textSecondary)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    startRename(session)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                .accessibilityLabel("Rename \(session.displayName)")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(NotchColors.controlSubtle)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(NotchColors.cardBorder, lineWidth: 1))
        )
    }

    private func startRename(_ session: TerminalSessionItem) {
        editingSessionID = session.id
        renameDraft = session.displayName
        manager.beginTextInput()
        DispatchQueue.main.async {
            isRenameFocused = true
        }
    }

    private func commitRename(_ session: TerminalSessionItem) {
        let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        cancelRename()
        guard !trimmed.isEmpty else { return }
        Task {
            let ok = await terminal.rename(session, to: trimmed)
            if ok {
                manager.showToast("Renamed terminal")
            }
        }
    }

    private func cancelRename() {
        editingSessionID = nil
        isRenameFocused = false
        manager.endTextInput()
    }

    private func counterTile(title: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9))
                .foregroundStyle(NotchColors.textSecondary)
                .lineLimit(1)
            Text("\(count)")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(NotchColors.textPrimary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(NotchColors.controlSubtle)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(NotchColors.cardBorder, lineWidth: 1))
        )
    }

    private func accentColor(for agent: AIAgentKind) -> Color {
        switch agent {
        case .antigravity: return NotchColors.accentPrimary
        case .geminiCLI: return NotchColors.statusHealthy
        case .claudeCode, .claudeDesktop: return NotchColors.statusWarning
        }
    }
}

// MARK: - 6. System Tab (Memory Monitor + Dev Live Activity)

struct SystemTabView: View {
    @ObservedObject var manager: NotchManager
    @ObservedObject var system: SystemMonitorService

    var body: some View {
        HStack(spacing: 10) {
            memoryCard
            devAndPortsCard
        }
        .onAppear {
            system.setSystemTabVisible(true)
        }
        .onDisappear {
            system.setSystemTabVisible(false)
        }
    }

    private var memoryCard: some View {
        let snap = system.snapshot
        let levelColor = pressureColor(snap.pressureLevel)

        return NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label("Memory", systemImage: "memorychip")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)

                    Text("\(snap.usedPercent)%")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(levelColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(levelColor.opacity(0.16)))

                    Spacer(minLength: 4)

                    Button(system.isPurging ? "Purging…" : "Purge") {
                        Task {
                            let message = await system.purgeMemoryCache()
                            manager.showToast(message)
                        }
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotchColors.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .disabled(system.isPurging)
                }

                memoryBar(snap)

                Text(
                    "App \(MemorySnapshot.formatBytes(snap.appBytes)) • Wired \(MemorySnapshot.formatBytes(snap.wiredBytes)) • Comp \(MemorySnapshot.formatBytes(snap.compressedBytes)) • Swap \(MemorySnapshot.formatBytes(snap.swapUsedBytes))"
                )
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(NotchColors.textSecondary)
                .lineLimit(1)

                Divider().overlay(NotchColors.cardBorder)

                if system.topConsumers.isEmpty {
                    Text("Scanning memory consumers…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(system.topConsumers) { consumer in
                                HStack(spacing: 6) {
                                    Text(consumer.name)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(NotchColors.textPrimary)
                                        .lineLimit(1)

                                    Spacer(minLength: 4)

                                    Text(MemorySnapshot.formatBytes(consumer.residentBytes))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(NotchColors.textSecondary)

                                    Button {
                                        if system.terminateProcess(pid: consumer.pid, name: consumer.name) {
                                            manager.showToast("Sent quit to \(consumer.name)")
                                        } else if let msg = system.statusMessage {
                                            manager.showToast(msg)
                                        }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(NotchColors.textSecondary)
                                            .frame(width: 18, height: 18)
                                    }
                                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 4))
                                    .accessibilityLabel("Quit \(consumer.name)")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func memoryBar(_ snap: MemorySnapshot) -> some View {
        let total = max(1.0, Double(snap.totalBytes))
        let appFrac = min(1.0, Double(snap.appBytes) / total)
        let wiredFrac = min(max(0.0, 1.0 - appFrac), Double(snap.wiredBytes) / total)
        let compFrac = min(max(0.0, 1.0 - appFrac - wiredFrac), Double(snap.compressedBytes) / total)

        return GeometryReader { proxy in
            HStack(spacing: 1) {
                Rectangle()
                    .fill(NotchColors.accentPrimary)
                    .frame(width: max(0, proxy.size.width * appFrac))
                Rectangle()
                    .fill(NotchColors.statusWarning)
                    .frame(width: max(0, proxy.size.width * wiredFrac))
                Rectangle()
                    .fill(NotchColors.statusAlert)
                    .frame(width: max(0, proxy.size.width * compFrac))
                Spacer(minLength: 0)
            }
            .background(NotchColors.controlSurface)
            .clipShape(Capsule())
        }
        .frame(height: 6)
    }

    private var devAndPortsCard: some View {
        let netSnapshot = system.network
        let netColor = networkStatusColor(netSnapshot.status)

        return NotchCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Label("Network", systemImage: "network")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(netColor)
                            .frame(width: 6, height: 6)
                        Text(netSnapshot.pillText)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(netColor)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(netColor.opacity(0.16)))
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 4)

                    Button {
                        system.refreshProcessesAndPorts()
                        system.refreshNetworkStatus(force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchColors.textSecondary)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                    .disabled(netSnapshot.status == .checking)
                    .accessibilityLabel("Refresh network and local ports")
                    .help("Refresh network and local ports")
                }

                Divider().overlay(NotchColors.cardBorder)

                Text("Local Ports")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(NotchColors.textSecondary)

                if system.localPorts.isEmpty {
                    Text("No local dev ports listening.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(NotchColors.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(system.localPorts) { port in
                                HStack(spacing: 6) {
                                    Text(verbatim: ":\(port.port)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(NotchColors.accentPrimary)

                                    Text(port.processName)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(NotchColors.textSecondary)
                                        .lineLimit(1)

                                    Spacer(minLength: 4)

                                    if port.isHTTP {
                                        Button("Open") {
                                            system.openLocalPort(port)
                                        }
                                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 5))
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(NotchColors.textPrimary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                    }

                                    Button {
                                        if system.terminateProcess(pid: port.pid, name: port.processName) {
                                            manager.showToast("Stopped :\(String(port.port))")
                                        } else if let msg = system.statusMessage {
                                            manager.showToast(msg)
                                        }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(NotchColors.textSecondary)
                                            .frame(width: 18, height: 18)
                                    }
                                    .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 4))
                                    .accessibilityLabel("Stop \(port.processName) on port \(String(port.port))")
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func pressureColor(_ level: MemoryPressureLevel) -> Color {
        switch level {
        case .nominal: return NotchColors.statusHealthy
        case .warning: return NotchColors.statusWarning
        case .critical: return NotchColors.statusAlert
        }
    }

    private func networkStatusColor(_ status: NetworkConnectionStatus) -> Color {
        switch status {
        case .online: return NotchColors.statusHealthy
        case .slow: return NotchColors.statusWarning
        case .noInternet, .offline: return NotchColors.statusAlert
        case .checking: return NotchColors.accentPrimary
        }
    }
}

// MARK: - 7. Inline Settings Tab (Gear Button Beside System)

struct InlineSettingsTabView: View {
    @ObservedObject var manager: NotchManager

    var body: some View {
        HStack(spacing: 10) {
            NotchCard {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Appearance & Idle")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)

                    HStack(spacing: 8) {
                        Text("Theme")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NotchColors.textPrimary)
                        Spacer(minLength: 8)
                        Button {
                            NotchPopupMenu.show(
                                items: NotchThemePreset.allCases.map { ($0.title, $0) },
                                selected: manager.themePreset
                            ) { chosen in
                                manager.themePreset = chosen
                            }
                        } label: {
                            settingsDropdownLabel(manager.themePreset.title)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Text("Idle width")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NotchColors.textPrimary)
                        Spacer(minLength: 8)
                        HStack(spacing: 2) {
                            ForEach(IdleNotchWidth.allCases) { widthOption in
                                let selected = manager.idleWidth == widthOption
                                Button {
                                    manager.idleWidth = widthOption
                                } label: {
                                    Text(widthOption.title)
                                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                        .foregroundStyle(selected ? NotchColors.textPrimary : NotchColors.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                                .fill(selected ? NotchColors.statusHealthy.opacity(0.24) : Color.clear)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                                .strokeBorder(
                                                    selected ? NotchColors.statusHealthy.opacity(0.75) : Color.clear,
                                                    lineWidth: 1
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(2)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(NotchColors.controlSurface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(NotchColors.cardBorder, lineWidth: 1)
                        )
                        .opacity(manager.idleAppearance.usesBottomChin ? 1 : 0.4)
                        .disabled(!manager.idleAppearance.usesBottomChin)
                    }

                    HStack(spacing: 8) {
                        Text("Idle notch")
                            .font(.system(size: 11.5))
                            .foregroundStyle(NotchColors.textPrimary)
                        Spacer(minLength: 8)
                        Button {
                            NotchPopupMenu.show(
                                items: IdleAppearance.allCases.map { ($0.title, $0) },
                                selected: manager.idleAppearance
                            ) { chosen in
                                manager.idleAppearance = chosen
                            }
                        } label: {
                            settingsDropdownLabel(manager.idleAppearance.title)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 0)

                    HStack {
                        Text("Calendar & Notes")
                            .font(.system(size: 10.5))
                            .foregroundStyle(NotchColors.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button("All Settings…") {
                            manager.onOpenFullSettings?()
                        }
                        .buttonStyle(NotchInteractiveButtonStyle(cornerRadius: 6))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                    }
                }
            }

            NotchCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Cards & Alerts")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NotchColors.textSecondary)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 5) {
                            toggleRow("Headphones connected card", isOn: $manager.headphonesCardEnabled)
                            toggleRow("Charging status card", isOn: $manager.chargingCardEnabled)
                            toggleRow("Low battery alerts", isOn: $manager.lowBatteryAlertsEnabled)
                            toggleRow("Quiet in fullscreen / screen share", isOn: $manager.fullscreenQuietEnabled)
                            toggleRow("Auto-expand on hover", isOn: $manager.hoverToExpandEnabled)
                            toggleRow("Notification sounds", isOn: $manager.alertSoundsEnabled)
                            toggleRow("RAM ≥ \(SystemLogic.ramAlertThresholdPercent)% alert", isOn: $manager.ramAlertEnabled)
                        }
                    }
                }
            }
        }
    }

    private func settingsDropdownLabel(_ title: String) -> some View {
        let palette = NotchColors.palette(for: manager.effectiveThemePreset)
        return HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
        }
        .foregroundStyle(palette.textPrimary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.controlSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(palette.controlBorder.opacity(0.65), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(NotchSwitchToggleStyle())
            .font(.system(size: 11.5))
            .foregroundStyle(NotchColors.textPrimary)
    }
}
