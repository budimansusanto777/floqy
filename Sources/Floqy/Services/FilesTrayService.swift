// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Combine
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

enum FilesTrayError: LocalizedError {
    case unsupportedFormat
    case processingFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "File format does not support this action."
        case .processingFailed(let message):
            return message
        }
    }
}

/// Manages staged files in the Files Smart Tray along with AirDrop, compression, and offline OCR.
@MainActor
final class FilesTrayService: ObservableObject {
    @Published private(set) var items: [StagedFileItem] = []
    @Published var selectedID: UUID?
    @Published private(set) var isProcessing: Bool = false
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]

    var onAutoCapturedScreenshot: ((StagedFileItem) -> Void)?

    private weak var activeOpenPanel: NSOpenPanel?
    private var screenshotWatcherSource: DispatchSourceFileSystemObject?
    private var watchedDirectoryURL: URL?
    private var knownScreenshotNames: Set<String> = []
    private var pendingThumbnailIDs: Set<UUID> = []
    private var screenshotScanTask: Task<Void, Never>?
    private var isDisplayAsleep = false

    private nonisolated static var trayTempDirectoryURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("FloqyTray", isDirectory: true)
    }

    init() {
        try? FileManager.default.removeItem(at: Self.trayTempDirectoryURL)
    }

    deinit {
        screenshotScanTask?.cancel()
        screenshotWatcherSource?.cancel()
    }

    func startScreenshotWatcher() {
        stopScreenshotWatcher(clearKnownNames: true)
        guard !isDisplayAsleep else { return }

        let suiteLocation = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        let dirURL = ScreenshotCatchLogic.screenshotDirectory(screencaptureLocation: suiteLocation)

        Task { [weak self] in
            let existingEntries = await Task.detached(priority: .utility) {
                try? FileManager.default.contentsOfDirectory(atPath: dirURL.path)
            }.value

            guard let self, !self.isDisplayAsleep, self.screenshotWatcherSource == nil, let existingEntries else {
                return
            }

            let fd = Darwin.open(dirURL.path, O_EVTONLY)
            guard fd >= 0 else { return }

            self.watchedDirectoryURL = dirURL
            self.knownScreenshotNames = Set(existingEntries)

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: .write,
                queue: DispatchQueue.global(qos: .utility)
            )
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.scheduleScreenshotScan()
                }
            }
            source.setCancelHandler {
                Darwin.close(fd)
            }
            self.screenshotWatcherSource = source
            source.resume()
        }
    }

    func ensureScreenshotWatcherActive() {
        guard screenshotWatcherSource == nil, !isDisplayAsleep else { return }
        startScreenshotWatcher()
    }

    func stopScreenshotWatcher(clearKnownNames: Bool = true) {
        screenshotScanTask?.cancel()
        screenshotScanTask = nil
        screenshotWatcherSource?.cancel()
        screenshotWatcherSource = nil
        watchedDirectoryURL = nil
        if clearKnownNames {
            knownScreenshotNames.removeAll()
        }
    }

    func setDisplayAsleep(_ asleep: Bool) {
        guard isDisplayAsleep != asleep else { return }
        isDisplayAsleep = asleep
        if asleep {
            stopScreenshotWatcher(clearKnownNames: false)
            thumbnails.removeAll()
            pendingThumbnailIDs.removeAll()
        } else {
            startScreenshotWatcher()
        }
    }

    private func scheduleScreenshotScan() {
        screenshotScanTask?.cancel()
        screenshotScanTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.scanForNewScreenshots()
        }
    }

    private func scanForNewScreenshots() {
        guard let dirURL = watchedDirectoryURL,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: dirURL.path) else {
            return
        }

        let currentSet = Set(entries)
        let addedNames = currentSet.subtracting(knownScreenshotNames)
        knownScreenshotNames = currentSet
        guard !addedNames.isEmpty else { return }

        let cutoff = Date().addingTimeInterval(-30)
        var captured: [(url: URL, createdAt: Date)] = []

        for name in addedNames where ScreenshotCatchLogic.isCandidateScreenshotFilename(name) {
            let fileURL = dirURL.appendingPathComponent(name)
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]),
                  values.isRegularFile == true,
                  (values.fileSize ?? 0) > 0 else {
                continue
            }
            let timestamp = values.creationDate ?? values.contentModificationDate ?? .distantPast
            guard timestamp >= cutoff else { continue }
            captured.append((fileURL, timestamp))
        }

        guard !captured.isEmpty else { return }
        let sortedURLs = captured.sorted { $0.createdAt < $1.createdAt }.map(\.url)
        stageFiles(sortedURLs)
        if let newestURL = sortedURLs.last?.standardizedFileURL,
           let matchedItem = items.first(where: { $0.url.standardizedFileURL == newestURL }) {
            onAutoCapturedScreenshot?(matchedItem)
        }
    }

    var selectedItem: StagedFileItem? {
        if let selectedID, let match = items.first(where: { $0.id == selectedID }) {
            return match
        }
        return items.first
    }

    func stageFiles(_ urls: [URL]) {
        var addedID: UUID?
        for url in urls {
            let standardized = url.standardizedFileURL
            if let existing = items.first(where: { $0.url.standardizedFileURL == standardized }) {
                addedID = existing.id
                continue
            }

            let values = try? standardized.resourceValues(forKeys: [.fileSizeKey])
            let size = Int64(values?.fileSize ?? 0)
            let item = StagedFileItem(url: standardized, byteSize: size)
            items.insert(item, at: 0)
            addedID = item.id
        }

        if items.count > 12 {
            for dropped in items.dropFirst(12) {
                cleanupManagedTempFile(dropped.url)
                thumbnails.removeValue(forKey: dropped.id)
                pendingThumbnailIDs.remove(dropped.id)
            }
            items = Array(items.prefix(12))
        }
        if let addedID {
            selectedID = addedID
        }
    }

    func thumbnail(for id: UUID) -> NSImage? {
        thumbnails[id]
    }

    func ensureThumbnail(for item: StagedFileItem) {
        guard item.kind == .image,
              thumbnails[item.id] == nil,
              !pendingThumbnailIDs.contains(item.id),
              !isDisplayAsleep else {
            return
        }

        let itemID = item.id
        let fileURL = item.url
        pendingThumbnailIDs.insert(itemID)

        Task { [weak self] in
            let cgImage = await Task.detached(priority: .utility) {
                Self.decodeThumbnailCGImage(at: fileURL, maxPixelSize: 96)
            }.value

            guard let self else { return }
            self.pendingThumbnailIDs.remove(itemID)
            guard !self.isDisplayAsleep,
                  self.items.contains(where: { $0.id == itemID }),
                  let cgImage else {
                return
            }
            self.thumbnails[itemID] = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
        }
    }

    func remove(_ id: UUID) {
        if let removed = items.first(where: { $0.id == id }) {
            cleanupManagedTempFile(removed.url)
        }
        detachItem(id)
    }

    func rename(_ item: StagedFileItem, toBaseName newBaseName: String) -> Result<StagedFileItem, Error> {
        let sourceURL = item.url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            return .failure(FilesTrayError.processingFailed("Original file no longer exists"))
        }
        guard let targetURL = StagedFileItem.renamedURL(from: sourceURL, newBaseName: newBaseName) else {
            return .failure(FilesTrayError.processingFailed("Invalid file name"))
        }
        if targetURL == sourceURL {
            return .success(item)
        }

        let isCaseOnlyChange = targetURL.path.lowercased() == sourceURL.path.lowercased()
        if !isCaseOnlyChange && FileManager.default.fileExists(atPath: targetURL.path) {
            return .failure(FilesTrayError.processingFailed("A file named \(targetURL.lastPathComponent) already exists"))
        }

        if let watchedDir = watchedDirectoryURL?.standardizedFileURL,
           targetURL.deletingLastPathComponent().standardizedFileURL == watchedDir {
            knownScreenshotNames.insert(targetURL.lastPathComponent)
        }

        do {
            try FileManager.default.moveItem(at: sourceURL, to: targetURL)
            let updated = StagedFileItem(id: item.id, url: targetURL, byteSize: item.byteSize)
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index] = updated
            }
            return .success(updated)
        } catch {
            return .failure(error)
        }
    }

    func moveToTrash(_ item: StagedFileItem) -> Result<String, Error> {
        do {
            try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
            knownScreenshotNames.remove(item.url.lastPathComponent)
            detachItem(item.id)
            return .success("Moved \(item.name) to Trash")
        } catch {
            return .failure(error)
        }
    }

    private func detachItem(_ id: UUID) {
        thumbnails.removeValue(forKey: id)
        pendingThumbnailIDs.remove(id)
        items.removeAll { $0.id == id }
        if selectedID == id {
            selectedID = items.first?.id
        }
    }

    func clearAll() {
        for item in items {
            cleanupManagedTempFile(item.url)
        }
        thumbnails.removeAll()
        pendingThumbnailIDs.removeAll()
        items.removeAll()
        selectedID = nil
    }

    func pickFilesFromPanel(onComplete: @escaping (Int) -> Void) {
        if let activeOpenPanel {
            NSApp.activate(ignoringOtherApps: true)
            activeOpenPanel.makeKeyAndOrderFront(nil)
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Add Files to Floqy Tray"
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        activeOpenPanel = panel

        panel.begin { [weak self] response in
            Task { @MainActor [weak self] in
                self?.activeOpenPanel = nil
                guard let self, response == .OK, !panel.urls.isEmpty else {
                    onComplete(0)
                    return
                }
                self.stageFiles(panel.urls)
                onComplete(panel.urls.count)
            }
        }
    }

    private func cleanupManagedTempFile(_ url: URL) {
        let dirPath = Self.trayTempDirectoryURL.standardizedFileURL.path
        let prefix = dirPath.hasSuffix("/") ? dirPath : dirPath + "/"
        if url.standardizedFileURL.path.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Smart Actions

    func shareViaAirDrop(_ item: StagedFileItem) -> String {
        guard let service = NSSharingService(named: .sendViaAirDrop) else {
            return "AirDrop unavailable"
        }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: [item.url])
        return "Opening AirDrop for \(item.name)"
    }

    func compress(_ item: StagedFileItem) async -> String {
        guard item.supportsCompression else {
            return "Only images and PDFs can be compressed"
        }

        isProcessing = true
        defer { isProcessing = false }

        do {
            let outputURL = try await Task.detached(priority: .userInitiated) {
                switch item.kind {
                case .image:
                    return try Self.compressImage(at: item.url)
                case .pdf:
                    return try Self.compressPDF(at: item.url)
                default:
                    throw FilesTrayError.unsupportedFormat
                }
            }.value

            let outSize = Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if item.byteSize > 0 && outSize >= item.byteSize {
                try? FileManager.default.removeItem(at: outputURL)
                return "\(item.name) is already optimal"
            }

            stageFiles([outputURL])
            if item.byteSize > 0 {
                let pct = max(1, Int(((Double(item.byteSize - outSize) / Double(item.byteSize)) * 100).rounded()))
                return "Compressed \(outputURL.lastPathComponent) (-\(pct)%)"
            }
            return "Compressed \(outputURL.lastPathComponent)"
        } catch {
            return error.localizedDescription
        }
    }

    func extractOCRText(_ item: StagedFileItem) async -> Result<String, Error> {
        guard item.supportsOCR else {
            return .failure(FilesTrayError.unsupportedFormat)
        }

        isProcessing = true
        defer { isProcessing = false }

        do {
            let recognized = try await Task.detached(priority: .userInitiated) {
                switch item.kind {
                case .image:
                    return try Self.recognizeTextInImage(at: item.url)
                case .pdf:
                    return try Self.recognizeTextInPDF(at: item.url)
                default:
                    throw FilesTrayError.unsupportedFormat
                }
            }.value

            let trimmed = recognized.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .failure(FilesTrayError.processingFailed("No readable text found"))
            }

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(trimmed, forType: .string)
            return .success(trimmed)
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Off-Main ImageIO / PDFKit / Vision Workers

    private nonisolated static func trayOutputDirectory() throws -> URL {
        let dir = trayTempDirectoryURL
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private nonisolated static func compressImage(at sourceURL: URL) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw FilesTrayError.processingFailed("Could not decode image")
        }

        let supportedTypes = (CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? []
        let webpType = "org.webmproject.webp"
        let useWebP = supportedTypes.contains(webpType)
        let targetType = useWebP ? webpType : UTType.jpeg.identifier
        let ext = useWebP ? "webp" : "jpg"

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let token = String(UUID().uuidString.prefix(6)).lowercased()
        let outURL = try trayOutputDirectory().appendingPathComponent("\(baseName)-\(token)-compressed.\(ext)")
        try? FileManager.default.removeItem(at: outURL)

        guard let destination = CGImageDestinationCreateWithURL(outURL as CFURL, targetType as CFString, 1, nil) else {
            throw FilesTrayError.processingFailed("Could not create compressed image")
        }

        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: 0.72
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw FilesTrayError.processingFailed("Image compression failed")
        }
        return outURL
    }

    private nonisolated static func compressPDF(at sourceURL: URL) throws -> URL {
        guard let doc = PDFDocument(url: sourceURL), doc.pageCount > 0 else {
            throw FilesTrayError.processingFailed("Could not open PDF")
        }

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let token = String(UUID().uuidString.prefix(6)).lowercased()
        let outURL = try trayOutputDirectory().appendingPathComponent("\(baseName)-\(token)-compressed.pdf")
        try? FileManager.default.removeItem(at: outURL)

        var firstBox = doc.page(at: 0)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let pdfContext = CGContext(outURL as CFURL, mediaBox: &firstBox, nil) else {
            throw FilesTrayError.processingFailed("Could not create output PDF")
        }

        let scale: CGFloat = 150.0 / 72.0
        for index in 0..<doc.pageCount {
            autoreleasepool {
                guard let page = doc.page(at: index) else { return }
                let pageBox = page.bounds(for: .mediaBox)
                let pixelWidth = max(1, Int(pageBox.width * scale))
                let pixelHeight = max(1, Int(pageBox.height * scale))

                guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                      let bitmapCtx = CGContext(
                        data: nil,
                        width: pixelWidth,
                        height: pixelHeight,
                        bitsPerComponent: 8,
                        bytesPerRow: 0,
                        space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      ) else {
                    return
                }

                bitmapCtx.setFillColor(NSColor.white.cgColor)
                bitmapCtx.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
                bitmapCtx.saveGState()
                bitmapCtx.scaleBy(x: scale, y: scale)
                page.draw(with: .mediaBox, to: bitmapCtx)
                bitmapCtx.restoreGState()

                guard let rendered = bitmapCtx.makeImage() else { return }
                let rep = NSBitmapImageRep(cgImage: rendered)
                guard let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.68]),
                      let provider = CGDataProvider(data: jpegData as CFData),
                      let jpegImage = CGImage(
                        jpegDataProviderSource: provider,
                        decode: nil,
                        shouldInterpolate: true,
                        intent: .defaultIntent
                      ) else {
                    return
                }

                pdfContext.beginPDFPage([kCGPDFContextMediaBox as String: pageBox] as CFDictionary)
                pdfContext.draw(jpegImage, in: CGRect(origin: .zero, size: pageBox.size))
                pdfContext.endPDFPage()
            }
        }

        pdfContext.closePDF()
        return outURL
    }

    private nonisolated static func recognizeTextInImage(at url: URL) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(url: url, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }

    private nonisolated static func recognizeTextInPDF(at url: URL) throws -> String {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else {
            throw FilesTrayError.processingFailed("Could not open PDF")
        }

        let pageLimit = min(5, doc.pageCount)
        var pageTexts: [String] = []

        for index in 0..<pageLimit {
            guard let page = doc.page(at: index) else { continue }
            let thumbnail = page.thumbnail(of: CGSize(width: 1600, height: 2200), for: .mediaBox)
            guard let cgImage = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                continue
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try handler.perform([request])
            let text = (request.results ?? [])
                .compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: "\n")
            if !text.isEmpty {
                pageTexts.append(text)
            }
        }

        return pageTexts.joined(separator: "\n\n")
    }

    private nonisolated static func decodeThumbnailCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        autoreleasepool {
            let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else {
                return nil
            }
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
        }
    }
}
