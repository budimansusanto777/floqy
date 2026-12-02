import CoreGraphics
import Foundation

@main
enum CoreSelfCheck {
    static func main() {
        checkNotchedScreenDetection()
        checkNonNotchedAndNilScreenFallbacks()
        checkPanelFramesMatchModes()
        checkHitRectsContainedAndOrderedByMode()
        checkNotchShellShapeGeneratesNonEmptyPaths()
        checkSixTabsAreSymmetrical()
        checkDailyFlowLogic()
        checkMonthGridLogic()
        checkProductivityToolsLogic()
        checkNotchEnhancementsLogic()
        checkSystemLogic()
        checkAIActivityLogic()
        checkHardwareStatusAndRestingEyesLogic()
        checkUpdateLogic()
        checkShortcutAndMirrorLogic()
        checkDualSlotCompactLogic()
        checkTerminalSessionLogic()
        checkCaffeineLogic()
        checkBluetoothGlanceLogic()
        print("CoreSelfCheck: 19/19 checks passed.")
    }

    private static func checkNotchedScreenDetection() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let leftAux = CGRect(x: 0, y: 944, width: 656, height: 38)
        let rightAux = CGRect(x: 856, y: 944, width: 656, height: 38)

        let geometry = NotchGeometry(
            screenFrame: screenFrame,
            auxiliaryTopLeftArea: leftAux,
            auxiliaryTopRightArea: rightAux
        )

        precondition(geometry.hasHardwareNotch, "Expected hardware notch to be detected")
        precondition(geometry.hardwareNotchSize.width == 200, "Unexpected notch width")
        precondition(geometry.hardwareNotchSize.height == 38, "Unexpected notch height")
        precondition(geometry.shellSize(for: .idle) == CGSize(width: 200, height: 38), "Idle size mismatch")
        precondition(geometry.notchSafeTopHeight == 38, "Safe top height should match hardware notch height")
        precondition(geometry.notchCenterGapWidth > geometry.hardwareNotchSize.width, "Center gap must clear hardware notch")
        precondition(geometry.shellSize(for: .compact(.music)).width > geometry.notchCenterGapWidth + 160, "Compact wings must clear hardware camera")
    }

    private static func checkNonNotchedAndNilScreenFallbacks() {
        let externalFrame = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let externalGeometry = NotchGeometry(
            screenFrame: externalFrame,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil
        )

        precondition(!externalGeometry.hasHardwareNotch, "External display should not report hardware notch")
        precondition(externalGeometry.hardwareNotchSize == CGSize(width: 196, height: 32), "External fallback mismatch")
        precondition(externalGeometry.shellSize(for: .idle) == CGSize(width: 196, height: 32), "Idle fallback mismatch")
        precondition(externalGeometry.notchSafeTopHeight == 24, "Fallback safe top height mismatch")

        let nilGeometry = NotchGeometry(screen: nil)
        precondition(!nilGeometry.hasHardwareNotch, "Nil screen should not report hardware notch")
        precondition(nilGeometry.screenFrame == NotchGeometry.fallbackScreenFrame, "Nil screen frame mismatch")
    }

    private static func checkPanelFramesMatchModes() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let leftAux = CGRect(x: 0, y: 944, width: 656, height: 38)
        let rightAux = CGRect(x: 856, y: 944, width: 656, height: 38)
        let geometry = NotchGeometry(
            screenFrame: screenFrame,
            auxiliaryTopLeftArea: leftAux,
            auxiliaryTopRightArea: rightAux
        )

        let idleFrame = geometry.panelFrame(for: .idle)
        precondition(idleFrame.size == CGSize(width: 200, height: 38), "Idle panel frame must match hardware notch exactly")
        precondition(abs(idleFrame.maxY - screenFrame.maxY) <= 0.5, "Idle panel must anchor to screen top")
        precondition(abs(idleFrame.midX - screenFrame.midX) <= 0.5, "Idle panel must center horizontally")

        let compactFrame = geometry.panelFrame(for: .compact(.music))
        precondition(compactFrame.height <= geometry.hardwareNotchSize.height + 12, "Compact panel height must stay tight")
        precondition(abs(compactFrame.maxY - screenFrame.maxY) <= 0.5, "Compact panel must anchor to screen top")

        let expandedOverview = geometry.panelFrame(for: .expanded, homeSubView: .overview, activeTab: .home)
        precondition(expandedOverview == geometry.panelCanvasFrame(), "Expanded overview frame must equal panelCanvasFrame")
        precondition(expandedOverview.width == 596 + NotchGeometry.horizontalPadding, "Expanded panel width mismatch")

        let expandedCalendar = geometry.panelFrame(for: .expanded, homeSubView: .calendar, activeTab: .home)
        precondition(expandedCalendar.height > expandedOverview.height, "Calendar mode height must exceed Overview height")
        let filesWhileCalendar = geometry.panelFrame(for: .expanded, homeSubView: .calendar, activeTab: .files)
        precondition(filesWhileCalendar.height == expandedOverview.height, "Non-Home tabs must stay at Overview height")

        let wideScreenFrame = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        let wideGeometry = NotchGeometry(
            screenFrame: wideScreenFrame,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 1131, width: 780, height: 38),
            auxiliaryTopRightArea: CGRect(x: 1020, y: 1131, width: 780, height: 38)
        )
        let wideExpandedSize = wideGeometry.shellSize(for: .expanded)
        precondition(wideExpandedSize.width == 636, "Wide notch expanded width mismatch")
        precondition((wideExpandedSize.width - 24 - wideGeometry.notchCenterGapWidth) / 2 >= 180, "Wide notch wings must keep at least 180pt")
    }

    private static func checkHitRectsContainedAndOrderedByMode() {
        let geometry = NotchGeometry(screen: nil)
        let canvasBounds = CGRect(origin: .zero, size: geometry.panelCanvasFrame().size)

        let idleOwnFrame = CGRect(origin: .zero, size: geometry.panelFrame(for: .idle).size)
        let idleHitOwn = geometry.hitRectInPanel(for: .idle)
        precondition(idleOwnFrame.contains(idleHitOwn), "Idle hit rect must fit inside idle panel frame")

        let idleHit = geometry.hitRectInPanel(for: .idle, in: canvasBounds.size)
        let compactHit = geometry.hitRectInPanel(for: .compact(.music), in: canvasBounds.size)
        let expandedHit = geometry.hitRectInPanel(for: .expanded, in: canvasBounds.size)

        precondition(canvasBounds.contains(idleHit), "Idle hit rect outside canvas")
        precondition(canvasBounds.contains(compactHit), "Compact hit rect outside canvas")
        precondition(canvasBounds.contains(expandedHit), "Expanded hit rect outside canvas")

        precondition(idleHit.width < compactHit.width, "Idle hit width should be smaller than compact")
        precondition(compactHit.width < expandedHit.width, "Compact hit width should be smaller than expanded")
        precondition(idleHit.maxY == canvasBounds.height, "Idle hit rect should touch top of panel")
        precondition(compactHit.maxY == canvasBounds.height, "Compact hit rect should touch top of panel")
        precondition(expandedHit.maxY == canvasBounds.height, "Expanded hit rect should touch top of panel")
    }

    private static func checkNotchShellShapeGeneratesNonEmptyPaths() {
        let geometry = NotchGeometry(screen: nil)
        for mode in [NotchMode.idle, .compact(.music), .expanded] {
            let size = geometry.shellSize(for: mode)
            let rect = CGRect(
                x: 0,
                y: 0,
                width: size.width + geometry.earPadding(for: mode),
                height: size.height
            )
            let path = NotchShellShape(
                topEarRadius: mode == .idle ? 0 : NotchGeometry.earWidth,
                bottomCornerRadius: geometry.bottomRadius(for: mode)
            ).path(in: rect)
            precondition(!path.isEmpty, "NotchShellShape path should not be empty")
        }
    }

    private static func checkSixTabsAreSymmetrical() {
        precondition(NotchTab.leftTabs.count == 3, "Expected 3 left tabs")
        precondition(NotchTab.rightTabs.count == 3, "Expected 3 right tabs")
        precondition(Set(NotchTab.leftTabs + NotchTab.rightTabs) == Set(NotchTab.allCases), "Tabs must cover all cases")
        precondition(NotchTab.clipboard.title == "Board", "Expected Clipboard tab title to be Board")
    }

    private static func checkDailyFlowLogic() {
        let meetURL = CalendarLogic.extractMeetingURL(from: [
            nil,
            "Join here: https://meet.google.com/abc-defg-hij.",
            "https://example.com/ignored"
        ])
        precondition(meetURL?.absoluteString == "https://meet.google.com/abc-defg-hij", "Failed to extract Google Meet URL")

        let zoomURL = CalendarLogic.extractMeetingURL(from: ["https://us02web.zoom.us/j/123456789?pwd=xyz"])
        precondition(zoomURL?.host == "us02web.zoom.us", "Failed to extract Zoom URL")

        let bareMeet = CalendarLogic.extractMeetingURL(from: ["meet.google.com/abc-defg-hij"])
        precondition(bareMeet?.absoluteString == "https://meet.google.com/abc-defg-hij", "Bare Meet URL must normalize to https")

        let zoomShort = CalendarLogic.extractMeetingURL(from: ["https://zoom.us/s/987654&amp;pwd=abc"])
        precondition(zoomShort?.absoluteString == "https://zoom.us/s/987654&pwd=abc" && CalendarLogic.meetingProvider(for: zoomShort!) == "Zoom", "Zoom /s/ + HTML &amp; URL parsing failed")

        let webexURL = CalendarLogic.extractMeetingURL(from: ["https://company.webex.com/meet/alex"])
        precondition(webexURL != nil && CalendarLogic.meetingProvider(for: webexURL!) == "Webex", "Webex URL parsing failed")

        let sampleNow = Date(timeIntervalSince1970: 1_700_000_000)
        struct TestCalendarEntry {
            let id: String
            let isAllDay: Bool
            let startDate: Date
            let endDate: Date
        }
        let sampleCalendar = [
            TestCalendarEntry(id: "allday-1", isAllDay: true, startDate: sampleNow.addingTimeInterval(-3600), endDate: sampleNow.addingTimeInterval(20 * 3600)),
            TestCalendarEntry(id: "allday-2", isAllDay: true, startDate: sampleNow.addingTimeInterval(-3600), endDate: sampleNow.addingTimeInterval(20 * 3600)),
            TestCalendarEntry(id: "allday-3", isAllDay: true, startDate: sampleNow.addingTimeInterval(-3600), endDate: sampleNow.addingTimeInterval(20 * 3600)),
            TestCalendarEntry(id: "timed-meeting", isAllDay: false, startDate: sampleNow.addingTimeInterval(180), endDate: sampleNow.addingTimeInterval(1980)),
        ]
        let prioritized = CalendarLogic.prioritizeUpcoming(
            sampleCalendar,
            isAllDay: \.isAllDay,
            startDate: \.startDate,
            endDate: \.endDate,
            now: sampleNow,
            upcomingEnd: sampleNow.addingTimeInterval(7 * 24 * 3600),
            limit: 3
        )
        precondition(prioritized.first?.id == "timed-meeting", "Timed meeting must precede all-day events even when capped")

        let ignoredURL = CalendarLogic.extractMeetingURL(from: ["https://github.com/budimansusanto777/floqy"])
        precondition(ignoredURL == nil, "Non-meeting URL should be ignored")

        precondition(CalendarLogic.meetingProvider(for: URL(string: "https://evil.com/meet.google.com/abc-defg-hij")!) == nil, "Spoofed Meet path must be rejected")
        precondition(CalendarLogic.meetingProvider(for: URL(string: "https://phish-zoom.us/j/123456")!) == nil, "Spoofed Zoom host must be rejected")
        precondition(CalendarLogic.meetingProvider(for: URL(string: "https://evil.com/teams.microsoft.com/meet/123")!) == nil, "Spoofed Teams path must be rejected")
        precondition(CalendarLogic.meetingProvider(for: URL(string: "https://meet.google.com/abc-defg-hij")!) == "Google Meet", "Valid Meet URL mismatch")
        precondition(CalendarLogic.meetingProvider(for: URL(string: "https://us02web.zoom.us/j/123456")!) == "Zoom", "Valid Zoom URL mismatch")
        precondition(CalendarLogic.meetingProvider(for: URL(string: "https://teams.live.com/meet/987654")!) == "Teams", "Valid Teams URL mismatch")

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        precondition(
            CalendarLogic.formatCountdown(from: now, to: now.addingTimeInterval(-60), end: now.addingTimeInterval(600)) == "Now",
            "Active meeting should show Now"
        )
        precondition(
            CalendarLogic.formatCountdown(from: now, to: now.addingTimeInterval(-3600), end: now.addingTimeInterval(-1)) == "Ended",
            "Ended meeting should show Ended"
        )
        precondition(
            CalendarLogic.formatCountdown(from: now, to: now.addingTimeInterval(-3600), end: now) == "Ended",
            "Meeting ending exactly now should show Ended"
        )

        var freshPomodoro = PomodoroState(durationMinutes: 1)
        precondition(freshPomodoro.isAtInitialStart, "Fresh stopped Pomodoro should be at initial start")
        freshPomodoro.isRunning = true
        precondition(!freshPomodoro.isAtInitialStart, "Running Pomodoro should not report initial start")
        _ = freshPomodoro.tick()
        freshPomodoro.isRunning = false
        precondition(!freshPomodoro.isAtInitialStart, "Paused Pomodoro mid-countdown should not report initial start")
        freshPomodoro.remainingSeconds = 0
        precondition(!freshPomodoro.isAtInitialStart, "Completed Pomodoro should not report initial start")

        precondition(PomodoroState.currentRound(completedSessions: 0) == 1, "Initial round must be 1")
        precondition(PomodoroState.lastCompletedRound(completedSessions: 1) == 1, "First completed alert must say Session 1")
        precondition(PomodoroState.currentRound(completedSessions: 1) == 2, "Next round after 1 completion must be 2")
        precondition(PomodoroState.lastCompletedRound(completedSessions: 4) == 4, "Fourth completed alert must say Session 4")
        precondition(PomodoroState.lastCompletedRound(completedSessions: 5) == 1, "Fifth completed alert wraps to Session 1")
        precondition(
            CalendarLogic.formatCountdown(from: now, to: now.addingTimeInterval(12 * 60), end: now.addingTimeInterval(42 * 60)) == "In 12 min",
            "12-minute countdown mismatch"
        )
        precondition(
            CalendarLogic.formatCountdown(from: now, to: now.addingTimeInterval(90 * 60), end: now.addingTimeInterval(120 * 60)) == "In 1h 30m",
            "Hour/minute countdown mismatch"
        )

        var pomo = PomodoroState(remainingSeconds: 2, isRunning: true)
        precondition(pomo.formattedTime == "00:02", "Pomodoro time formatting mismatch")
        precondition(!pomo.tick() && pomo.remainingSeconds == 1 && pomo.isRunning, "First tick should decrement")
        precondition(pomo.tick() && pomo.remainingSeconds == 0 && !pomo.isRunning, "Second tick should complete")
        pomo.reset()
        precondition(pomo.remainingSeconds == PomodoroState.defaultDuration && !pomo.isRunning, "Reset mismatch")

        pomo.setDuration(minutes: 0)
        precondition(pomo.durationMinutes == 1 && pomo.formattedTime == "01:00", "Min duration clamp mismatch")
        pomo.setDuration(minutes: 999)
        precondition(pomo.durationMinutes == 120 && pomo.formattedTime == "120:00", "Max duration clamp mismatch")
        pomo.setDuration(minutes: 45)
        precondition(pomo.durationMinutes == 45 && pomo.formattedTime == "45:00", "45m preset mismatch")
        _ = pomo.tick()
        pomo.reset()
        precondition(pomo.remainingSeconds == 45 * 60 && !pomo.isRunning, "Reset must restore configured duration")

        precondition(NowPlayingTrack.formatDuration(88) == "1:28", "Duration format mismatch")
        precondition(NowPlayingTrack.formatDuration(-5) == "0:00", "Negative duration format mismatch")
        precondition(MusicSource.allCases == [.spotify, .appleMusic], "MusicSource case order mismatch")
        precondition(MusicSource.spotify.shortName == "Spotify" && MusicSource.appleMusic.shortName == "Music", "MusicSource shortName mismatch")

        let sample = [TodoItem(title: "Ship Phase 1", isDone: false)]
        let encoded = try? JSONEncoder().encode(sample)
        let decoded = encoded.flatMap { try? JSONDecoder().decode([TodoItem].self, from: $0) }
        precondition(decoded == sample, "TodoItem JSON round-trip mismatch")
    }

    private static func checkMonthGridLogic() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        let augAnchor = cal.date(from: DateComponents(year: 2026, month: 8, day: 15))!
        let augBounds = CalendarLogic.monthBounds(for: augAnchor, calendar: cal)
        let augCells = CalendarLogic.monthGridCells(for: augAnchor, calendar: cal)
        precondition(CalendarLogic.dayKey(for: augBounds.start, calendar: cal) == "2026-08-01", "Month start mismatch")
        precondition(CalendarLogic.dayKey(for: augBounds.end, calendar: cal) == "2026-09-01", "Month end mismatch")
        precondition(augCells.count == 37, "August 2026 grid should have 6 leading blanks + 31 days")
        precondition(augCells.prefix(6).allSatisfy { $0.date == nil }, "First 6 cells must be blank")
        precondition(augCells.last?.dayNumber == 31, "Last day should be 31")
    }

    private static func checkProductivityToolsLogic() {
        // File classification & formatting
        precondition(StagedFileItem.classify(pathExtension: "heic") == .image, "HEIC should classify as image")
        precondition(StagedFileItem.classify(pathExtension: "PDF") == .pdf, "PDF classification mismatch")
        precondition(StagedFileItem.classify(pathExtension: "swift") == .code, "Swift should classify as code")
        precondition(StagedFileItem.formatByteCount(840 * 1024) == "840 KB", "KB formatting mismatch")
        precondition(StagedFileItem.formatByteCount(2_516_582) == "2.4 MB", "MB formatting mismatch")

        // File rename resolution
        let sampleShot = URL(fileURLWithPath: "/tmp/Screenshot 2026.png")
        precondition(
            StagedFileItem.renamedURL(from: sampleShot, newBaseName: "hero-shot")?.lastPathComponent == "hero-shot.png",
            "Rename must preserve original extension"
        )
        precondition(
            StagedFileItem.renamedURL(from: sampleShot, newBaseName: "hero-shot.png")?.lastPathComponent == "hero-shot.png",
            "Rename must not double-append extension"
        )
        precondition(StagedFileItem.renamedURL(from: sampleShot, newBaseName: "   ") == nil, "Empty rename must be rejected")
        precondition(StagedFileItem.renamedURL(from: sampleShot, newBaseName: "bad/name") == nil, "Slash in rename must be rejected")
        precondition(StagedFileItem.renamedURL(from: sampleShot, newBaseName: "bad:name") == nil, "Colon in rename must be rejected")

        // Obsidian path & entry formatting
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let refDate = cal.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 9, minute: 5))!
        precondition(
            ObsidianLogic.resolveRelativePath(for: .quickIdeas, date: refDate) == "Inbox/Quick-Ideas.md",
            "Quick Ideas path mismatch"
        )
        let entry = ObsidianLogic.formatMarkdownEntry(
            body: "Test note #floqy",
            tags: ["#floqy", "idea", "#IDEA"],
            timestamp: refDate
        )
        precondition(entry.hasSuffix("Test note #floqy #idea\n"), "Obsidian entry deduplication mismatch: \(entry)")

        let vault = URL(fileURLWithPath: "/tmp/MyVault")
        precondition(ObsidianLogic.safeTargetURL(vaultURL: vault, relativePath: "Daily/2026-11-25.md") != nil, "Valid vault path rejected")
        precondition(ObsidianLogic.safeTargetURL(vaultURL: vault, relativePath: "../../etc/passwd") == nil, "Path traversal must be blocked")

        let fmObsidian = FileManager.default
        let symlinkRoot = fmObsidian.temporaryDirectory.appendingPathComponent("FloqyObsidianTest-\(UUID().uuidString)", isDirectory: true)
        let realVault = symlinkRoot.appendingPathComponent("Vault", isDirectory: true)
        let outsideFile = symlinkRoot.appendingPathComponent("secret.md")
        try? fmObsidian.createDirectory(at: realVault.appendingPathComponent("Daily"), withIntermediateDirectories: true)
        try? Data("outside".utf8).write(to: outsideFile)
        try? fmObsidian.createSymbolicLink(
            atPath: realVault.appendingPathComponent("Inbox.md").path,
            withDestinationPath: outsideFile.path
        )
        precondition(
            ObsidianLogic.safeTargetURL(vaultURL: realVault, relativePath: "Inbox.md") == nil,
            "Symlink escaping vault must be rejected"
        )
        try? fmObsidian.removeItem(at: symlinkRoot)

        // Clipboard classification & filtering
        precondition(ClipboardLogic.shouldIgnorePasteboardTypes(["org.nspasteboard.ConcealedType", "public.utf8-plain-text"]), "Concealed pasteboard type must be ignored")
        precondition(ClipboardLogic.shouldIgnorePasteboardTypes(["org.nspasteboard.TransientType"]), "Transient pasteboard type must be ignored")
        precondition(ClipboardLogic.shouldIgnorePasteboardTypes(["com.agilebits.onepassword"]), "1Password pasteboard type must be ignored")
        precondition(!ClipboardLogic.shouldIgnorePasteboardTypes(["public.utf8-plain-text"]), "Plain text pasteboard must be captured")

        precondition(ClipboardLogic.classifyText("https://github.com/budimansusanto777/floqy") == .url, "URL classification failed")
        precondition(ClipboardLogic.classifyText("func hello() { return }") == .code, "Code classification failed")
        precondition(ClipboardLogic.classifyText("Plain reminder note") == .text, "Plain text classification failed")

        let older = ClipboardEntry(kind: .text, textContent: "alpha note", isPinned: false, createdAt: refDate)
        let pinned = ClipboardEntry(kind: .url, textContent: "https://example.com", isPinned: true, createdAt: refDate.addingTimeInterval(-100))
        let newer = ClipboardEntry(kind: .code, textContent: "let alpha = 1", isPinned: false, createdAt: refDate.addingTimeInterval(60))
        let spilledImage = ClipboardEntry(
            kind: .image,
            textContent: "Image (1920 × 1080)",
            imageData: Data([0x89, 0x50]),
            fullImageURL: URL(fileURLWithPath: "/tmp/test-clip.img")
        )
        precondition(spilledImage.fullImageURL?.lastPathComponent == "test-clip.img", "Spilled clipboard image URL mismatch")

        let sortedAll = ClipboardLogic.filterAndSort([older, pinned, newer], query: "")
        precondition(sortedAll.map(\.id) == [pinned.id, newer.id, older.id], "Pinned must sort first, then newest")

        let filtered = ClipboardLogic.filterAndSort([older, pinned, newer], query: "alpha")
        precondition(filtered.map(\.id) == [newer.id, older.id], "Search filter mismatch")

        precondition(ClipboardLogic.isTextWithinRetentionLimit("short snippet"), "Normal snippet must stay within limit")
        let oversized = String(repeating: "a", count: ClipboardLogic.maxTextUTF8Bytes + 1)
        precondition(!ClipboardLogic.isTextWithinRetentionLimit(oversized), "Oversized text >256KB must be rejected")

        let staleUnpinned = ClipboardEntry(kind: .text, textContent: "old", isPinned: false, createdAt: refDate.addingTimeInterval(-ClipboardLogic.unpinnedRetentionSeconds - 10))
        let stalePinned = ClipboardEntry(kind: .text, textContent: "old pin", isPinned: true, createdAt: refDate.addingTimeInterval(-ClipboardLogic.unpinnedRetentionSeconds - 10))
        let freshUnpinned = ClipboardEntry(kind: .text, textContent: "fresh", isPinned: false, createdAt: refDate.addingTimeInterval(-60))
        let expiredIDs = ClipboardLogic.expiredUnpinnedIDs(in: [staleUnpinned, stalePinned, freshUnpinned], now: refDate)
        precondition(expiredIDs == [staleUnpinned.id], "Only stale unpinned entries (>24h) must expire")
    }

    private static func checkNotchEnhancementsLogic() {
        let geometry = NotchGeometry(screen: nil)
        let alert = NotchAlert.pomodoroComplete(durationMinutes: 25)
        let compactSize = geometry.shellSize(for: .compact(.pomodoro))
        let alertSize = geometry.shellSize(for: .alert(alert))
        let alertFrame = geometry.panelFrame(for: .alert(alert))
        let alertHit = geometry.hitRectInPanel(for: .alert(alert))
        let centeredIdle = geometry.centeredFrame(size: CGSize(width: 196, height: 54))
        let centeredExpanded = geometry.centeredFrame(size: CGSize(width: 620, height: 268))
        precondition(abs(centeredIdle.midX - round(geometry.screenFrame.midX)) <= 0.5 && centeredIdle.maxY == geometry.screenFrame.maxY, "Idle centeredFrame must anchor top-center")
        precondition(abs(centeredExpanded.midX - round(geometry.screenFrame.midX)) <= 0.5 && centeredExpanded.maxY == geometry.screenFrame.maxY, "Expanded centeredFrame must anchor top-center")
        precondition(alertSize.height > compactSize.height, "Alert shell must expand vertically beyond compact height")
        precondition(CGRect(origin: .zero, size: alertFrame.size).contains(alertHit), "Alert hit rect must fit inside alert panel")

        var shape = NotchShellShape(topEarRadius: 12, bottomCornerRadius: 22)
        shape.animatableData = .init(.init(6, 18), .init(0, 0))
        precondition(shape.topEarRadius == 6 && shape.bottomCornerRadius == 18, "NotchShellShape AnimatablePair mismatch")
        let clampedPath = NotchShellShape(topEarRadius: -2, bottomCornerRadius: -4).path(in: CGRect(x: 0, y: 0, width: 200, height: 38))
        precondition(!clampedPath.isEmpty, "NotchShellShape must clamp negative radii safely")

        var centeredShape = CenteredNotchShellShape(
            shellWidth: 316,
            shellHeight: 34,
            shell: NotchShellShape(topEarRadius: 12, bottomCornerRadius: 12)
        )
        centeredShape.animatableData = .init(.init(340, 44), .init(.init(8, 16), .init(0, 0)))
        precondition(
            centeredShape.shellWidth == 340
                && centeredShape.shellHeight == 44
                && centeredShape.shell.topEarRadius == 8
                && centeredShape.shell.bottomCornerRadius == 16,
            "CenteredNotchShellShape animatableData round-trip mismatch"
        )
        let canvasBounds = CGRect(x: 0, y: 0, width: 624, height: 230)
        let centeredPath = CenteredNotchShellShape(
            shellWidth: 316,
            shellHeight: 34,
            shell: NotchShellShape(topEarRadius: 12, bottomCornerRadius: 12)
        ).path(in: canvasBounds)
        let centeredRect = centeredPath.boundingRect
        precondition(
            abs(centeredRect.midX - 312) <= 0.5
                && centeredRect.minY <= 0.5
                && abs(centeredRect.width - 316) <= 1,
            "CenteredNotchShellShape must stay top-centered inside expanded bounds"
        )
        let oversizedRect = CenteredNotchShellShape(
            shellWidth: 700,
            shellHeight: 300,
            shell: NotchShellShape(topEarRadius: 12, bottomCornerRadius: 26)
        ).path(in: canvasBounds).boundingRect
        precondition(
            oversizedRect.minX >= -0.5
                && oversizedRect.maxX <= 624.5
                && oversizedRect.minY >= -0.5
                && oversizedRect.maxY <= 230.5,
            "CenteredNotchShellShape must clamp oversized dimensions inside canvas bounds"
        )

        var pomo = PomodoroState(durationMinutes: 2)
        precondition(!pomo.isPaused && pomo.remainingProgress == 1.0, "Fresh Pomodoro must not report paused")
        pomo.toggleForCheck()
        _ = pomo.tick()
        pomo.isRunning = false
        precondition(pomo.isPaused, "Stopped mid-session Pomodoro must report paused")
        precondition(pomo.remainingProgress > 0.9 && pomo.remainingProgress < 1.0, "Remaining progress mismatch")

        let teamsMeet = CalendarLogic.extractMeetingURL(from: ["https://teams.microsoft.com/meet/123456"])
        precondition(teamsMeet != nil && CalendarLogic.meetingProvider(for: teamsMeet!) == "Teams", "Teams /meet/ URL parsing failed")

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let end = now.addingTimeInterval(3600)
        precondition(CalendarLogic.meetingAlertStage(now: now, startDate: now.addingTimeInterval(360), endDate: end) == nil, "6m ahead must not trigger")
        precondition(CalendarLogic.meetingAlertStage(now: now, startDate: now.addingTimeInterval(250), endDate: end) == .headsUp(minutesRemaining: 5), "5m heads-up mismatch")
        precondition(CalendarLogic.meetingAlertStage(now: now, startDate: now.addingTimeInterval(-30), endDate: end) == .startingNow, "Starting now mismatch")
        precondition(CalendarLogic.meetingAlertStage(now: now, startDate: now.addingTimeInterval(-180), endDate: end) == nil, "After 2m start window must stop triggering")

        let resolvedAlert = NotchMode.resolvedCollapsedMode(
            activeAlert: alert,
            hasMeetingHeadsUp: true,
            pomodoroRunning: true,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: true,
            isMusicPlaying: true
        )
        precondition(resolvedAlert == .alert(alert), "Alert must win highest priority")

        let resolvedHeadsUp = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: true,
            pomodoroRunning: true,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: true,
            isMusicPlaying: true
        )
        precondition(resolvedHeadsUp == .compact(.meeting), "Meeting heads-up must precede Pomodoro")

        let resolvedRunningWinsMusic = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: true,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: true,
            isMusicPlaying: true
        )
        precondition(resolvedRunningWinsMusic == .compact(.pomodoro), "Running Pomodoro must precede Music")

        let resolvedMusicWinsPaused = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: true,
            showPausedPomodoroInNotch: true,
            isMusicPlaying: true
        )
        precondition(resolvedMusicWinsPaused == .compact(.music), "Playing Music must precede paused Pomodoro")

        let resolvedPausedShown = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: true,
            showPausedPomodoroInNotch: true,
            isMusicPlaying: false
        )
        precondition(resolvedPausedShown == .compact(.pomodoro), "Paused Pomodoro should show when music is silent and toggle is ON")

        let resolvedPausedHidden = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: true,
            showPausedPomodoroInNotch: false,
            isMusicPlaying: false
        )
        precondition(resolvedPausedHidden == .idle, "Paused Pomodoro should return Idle when music is silent and toggle is OFF")
    }

    private static func checkSystemLogic() {
        let gb: UInt64 = 1_073_741_824
        let mb: UInt64 = 1_048_576
        let snapNominal = MemorySnapshot(
            totalBytes: 16 * gb,
            appBytes: 6 * gb,
            wiredBytes: 2 * gb,
            compressedBytes: 1 * gb,
            swapUsedBytes: 256 * mb,
            freeBytes: 7 * gb
        )
        precondition(snapNominal.usedBytes == 9 * gb, "Used bytes sum mismatch")
        precondition(snapNominal.usedPercent == 56, "Expected ~56% RAM usage, got \(snapNominal.usedPercent)")
        precondition(snapNominal.pressureLevel == .nominal, "Expected nominal pressure")
        precondition(MemorySnapshot.formatBytes(12 * gb) == "12.0 GB", "GB formatting mismatch")
        precondition(MemorySnapshot.formatBytes(512 * mb) == "512 MB", "MB formatting mismatch")

        let snapCritical = MemorySnapshot(
            totalBytes: 16 * gb,
            appBytes: 10 * gb,
            wiredBytes: 3 * gb,
            compressedBytes: 1 * gb,
            swapUsedBytes: 2 * gb,
            freeBytes: 2 * gb
        )
        precondition(snapCritical.usedPercent == 88, "Critical RAM percent mismatch")
        precondition(snapCritical.pressureLevel == .critical, "Expected critical pressure >=85%")

        let samplePS = """
          120 512000 /System/Library/CoreServices/Finder.app/Contents/MacOS/Finder
          450 2097152 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
          890 1048576 /Applications/Visual Studio Code.app/Contents/MacOS/Code Helper
          999 409600 /Users/dev/build/Floqy.app/Contents/MacOS/Floqy
        """
        let consumers = SystemLogic.parseTopMemoryProcesses(psOutput: samplePS, limit: 5, selfPID: 999)
        precondition(consumers.count == 2, "Protected/self processes must be filtered: got \(consumers.count)")
        precondition(consumers[0].pid == 450 && consumers[0].name == "Google Chrome", "Top consumer mismatch")
        precondition(consumers[0].residentBytes == 2 * gb, "Resident byte conversion mismatch")

        let sampleLsof = """
        p101
        cnode
        n*:3000
        p102
        cpostgres
        n127.0.0.1:5432
        p103
        ccustom
        n*:9099
        p104
        cother
        n*:3000
        p105
        cephem
        n*:55100
        """
        let ports = SystemLogic.parseListeningPorts(lsofOutput: sampleLsof + "\np106\ncFinder\nn*:3030\n", limit: 10)
        precondition(ports.count == 3, "Duplicate, ephemeral, and protected ports must be filtered: got \(ports.count)")
        precondition(ports[0].port == 3000 && ports[0].isHTTP, "Preferred dev port ordering/HTTP flag mismatch")
        precondition(ports[1].port == 5432 && !ports[1].isHTTP, "Postgres port should not be flagged HTTP")
        precondition(ports[2].port == 9099, "Fallback ascending port mismatch")

        precondition(
            MusicLogic.isTrustedArtworkURL(URL(string: "https://i.scdn.co/image/ab67616d0000b273")!)
                && !MusicLogic.isTrustedArtworkURL(URL(string: "file:///etc/passwd")!)
                && !MusicLogic.isTrustedArtworkURL(URL(string: "http://127.0.0.1:8080/art.png")!),
            "Music artwork URL trust validation failed"
        )

        let resolvedMem = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: true,
            showPausedPomodoroInNotch: true,
            isMemoryAlertActive: true,
            isMusicPlaying: true
        )
        precondition(resolvedMem == .compact(.memory), "High RAM alert must precede Music & paused Pomodoro")

        // Lightweight network status classification, pill text, alerts, and compact priority
        precondition(NetworkLogic.classifyOnline(latencyMs: 0) == .online(latencyMs: 1), "Online latency must clamp to >= 1ms")
        precondition(NetworkLogic.classifyOnline(latencyMs: 249) == .online(latencyMs: 249), "249ms should remain healthy")
        precondition(NetworkLogic.classifyOnline(latencyMs: 250) == .slow(latencyMs: 250), "250ms+ should classify as slow")
        precondition(
            NetworkStatusSnapshot(status: .online(latencyMs: 18), interface: .wifi).pillText == "Wi-Fi · 18 ms",
            "Online Wi-Fi pill text mismatch"
        )
        precondition(
            NetworkStatusSnapshot(status: .slow(latencyMs: 340), interface: .ethernet).pillText == "LAN · 340 ms",
            "Slow LAN pill text mismatch"
        )
        precondition(
            NetworkStatusSnapshot(status: .noInternet, interface: .wifi).pillText == "No Internet",
            "No Internet pill text mismatch"
        )
        precondition(
            NetworkStatusSnapshot(status: .offline, interface: .none).pillText == "Offline",
            "Offline pill text mismatch"
        )
        precondition(
            NetworkLogic.alertForTransition(previous: nil, current: .offline, interface: .none) == nil,
            "Initial launch status must not trigger alert"
        )
        precondition(
            NetworkLogic.alertForTransition(previous: .online(latencyMs: 18), current: .slow(latencyMs: 340), interface: .wifi) == nil,
            "High latency transition must stay quiet"
        )
        precondition(
            NetworkLogic.alertForTransition(previous: .online(latencyMs: 18), current: .noInternet, interface: .wifi) == .noInternet(interface: "Wi-Fi"),
            "Online -> NoInternet must alert"
        )
        precondition(
            NetworkLogic.alertForTransition(previous: .noInternet, current: .offline, interface: .none) == nil,
            "NoInternet -> Offline must not duplicate drop alert"
        )
        precondition(
            NetworkLogic.alertForTransition(previous: .offline, current: .online(latencyMs: 22), interface: .wifi) == .backOnline(interface: "Wi-Fi", latencyMs: 22),
            "Offline -> Online must trigger recovery alert"
        )
        precondition(
            NetworkLogic.retryDelayMilliseconds(attempt: 0) == 1_500
                && NetworkLogic.retryDelayMilliseconds(attempt: 1) == 3_500
                && NetworkLogic.retryDelayMilliseconds(attempt: 2) == 8_000
                && NetworkLogic.retryDelayMilliseconds(attempt: 3) == 30_000
                && NetworkLogic.retryDelayMilliseconds(attempt: 10) == 30_000,
            "Network retry delay schedule mismatch"
        )

        let netMusicActivities = CompactActivity.activeActivities(
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: false,
            isNetworkDisconnected: true,
            isMusicPlaying: true
        )
        let netLayout = CompactActivity.dualSlotLayout(active: netMusicActivities)
        precondition(
            netLayout?.left == .music && netLayout?.right == .network,
            "Disconnected network must pair on right wing beside Music"
        )
    }

    private static func checkAIActivityLogic() {
        let parsedDone = AIActivityLogic.parseIncomingURL(URL(string: "floqy://ai?agent=antigravity&state=done")!)
        precondition(parsedDone == AIAgentEvent(agent: .antigravity, state: .done), "Failed to parse Antigravity done URL")
        let parsedWorking = AIActivityLogic.parseIncomingURL(URL(string: "floqy://ai?agent=geminiCLI&state=working")!)
        precondition(parsedWorking == AIAgentEvent(agent: .geminiCLI, state: .working), "Failed to parse Gemini CLI working URL")
        let parsedPermission = AIActivityLogic.parseIncomingURL(URL(string: "floqy://ai?agent=claudeCode&state=permission")!)
        precondition(parsedPermission == AIAgentEvent(agent: .claudeCode, state: .permission), "Failed to parse Claude Code permission URL")
        precondition(AIActivityLogic.parseIncomingURL(URL(string: "https://example.com/ai")!) == nil, "Non-floqy URL must be ignored")

        // Antigravity hooks.json non-destructive upsert/remove
        let existingAgy = #"{"user-hook":{"enabled":true}}"#
        let mergedAgy = AIActivityLogic.upsertHook(in: existingAgy, for: .antigravity)
        precondition(mergedAgy?.contains("user-hook") == true && AIActivityLogic.isHookInstalled(in: mergedAgy, for: .antigravity), "Antigravity hook upsert failed")
        let cleanedAgy = AIActivityLogic.removeHook(from: mergedAgy, for: .antigravity)
        precondition(cleanedAgy?.contains("user-hook") == true && !AIActivityLogic.isHookInstalled(in: cleanedAgy, for: .antigravity), "Antigravity hook remove failed")

        // Gemini CLI settings.json non-destructive upsert/remove
        let existingGem = #"{"theme":"dark","hooks":{"BeforeTool":[{"matcher":"*","hooks":[{"name":"other","type":"command","command":"echo 1"}]}]}}"#
        let mergedGem = AIActivityLogic.upsertHook(in: existingGem, for: .geminiCLI)
        precondition(mergedGem?.contains("BeforeTool") == true && AIActivityLogic.isHookInstalled(in: mergedGem, for: .geminiCLI), "Gemini CLI hook upsert failed")
        let cleanedGem = AIActivityLogic.removeHook(from: mergedGem, for: .geminiCLI)
        precondition(cleanedGem?.contains("BeforeTool") == true && !AIActivityLogic.isHookInstalled(in: cleanedGem, for: .geminiCLI), "Gemini CLI hook remove failed")

        // Claude Code settings.json non-destructive upsert/remove
        let existingClaude = #"{"model":"sonnet","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say hi"}]}]}}"#
        let mergedClaude = AIActivityLogic.upsertHook(in: existingClaude, for: .claudeCode)
        precondition(
            mergedClaude?.contains("say hi") == true
                && mergedClaude?.contains("PreToolUse") == true
                && mergedClaude?.contains("PermissionRequest") == true
                && AIActivityLogic.isHookInstalled(in: mergedClaude, for: .claudeCode),
            "Claude Code hook upsert failed"
        )
        let cleanedClaude = AIActivityLogic.removeHook(from: mergedClaude, for: .claudeCode)
        precondition(
            cleanedClaude?.contains("say hi") == true
                && cleanedClaude?.contains("PreToolUse") == false
                && cleanedClaude?.contains("PermissionRequest") == false
                && !AIActivityLogic.isHookInstalled(in: cleanedClaude, for: .claudeCode),
            "Claude Code hook remove failed"
        )

        precondition(AIActivityLogic.formatElapsedSeconds(8) == "8s", "Short elapsed seconds format mismatch")
        precondition(AIActivityLogic.formatElapsedSeconds(74) == "1m 14s", "Minute elapsed seconds format mismatch")

        let t0 = Date(timeIntervalSince1970: 1_000)
        var sessions: [ActiveAISession] = []
        let r1 = AIActivityLogic.applyEvent(AIAgentEvent(agent: .antigravity, state: .working), to: sessions, now: t0)
        sessions = r1.sessions
        precondition(sessions.map(\.agent) == [.antigravity], "First active AI session mismatch")

        let r2 = AIActivityLogic.applyEvent(AIAgentEvent(agent: .claudeCode, state: .working), to: sessions, now: t0.addingTimeInterval(5))
        sessions = r2.sessions
        precondition(sessions.map(\.agent) == [.antigravity, .claudeCode], "Concurrent AI sessions must both remain active")

        let r3 = AIActivityLogic.applyEvent(AIAgentEvent(agent: .claudeCode, state: .done), to: sessions, now: t0.addingTimeInterval(12))
        sessions = r3.sessions
        precondition(r3.completedDurationSeconds == 7, "Claude duration mismatch")
        precondition(sessions == [ActiveAISession(agent: .antigravity, state: .working, startedAt: t0)], "Antigravity must remain active after Claude finishes")

        let r4 = AIActivityLogic.applyEvent(AIAgentEvent(agent: .antigravity, state: .done), to: sessions, now: t0.addingTimeInterval(20))
        precondition(r4.completedDurationSeconds == 20 && r4.sessions.isEmpty, "Final done should report total Antigravity duration and clear sessions")

        // Invalid JSON guard
        precondition(AIActivityLogic.upsertHook(in: "{bad json", for: .antigravity) == nil, "Invalid JSON must fail safely")

        // Local Claude JSONL usage parsing
        let now = Date()
        let iso = ISO8601DateFormatter()
        let recentTS = iso.string(from: now.addingTimeInterval(60))
        let oldTS = iso.string(from: now.addingTimeInterval(-3600))
        let sampleJSONL = """
        {bad json line without usage
        {"timestamp":"\(recentTS)","message":{"model":"claude-3-5-sonnet","content":"no usage object"}}
        {"timestamp":"\(oldTS)","message":{"model":"claude-3-5-sonnet","usage":{"input_tokens":500,"output_tokens":500}}}
        {"timestamp":"\(recentTS)","message":{"model":"claude-sonnet-4-5","usage":{"input_tokens":1000,"output_tokens":200,"cache_read_input_tokens":300,"cache_creation_input_tokens":100}}}
        """
        let summary = AIActivityLogic.parseClaudeJSONLUsage(jsonlContent: sampleJSONL, since: now)
        precondition(summary.inputTokens == 1000 && summary.outputTokens == 200 && summary.totalTokens == 1600, "Claude JSONL usage parse mismatch")

        let streamFile = FileManager.default.temporaryDirectory.appendingPathComponent("floqy-stream-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: streamFile) }
        let hugePad = String(repeating: "x", count: 400)
        let streamPayload = sampleJSONL + "\n{\"timestamp\":\"\(recentTS)\",\"blob\":\"\(hugePad)\"}\n{\"timestamp\":\"\(recentTS)\",\"message\":{\"model\":\"claude-haiku\",\"usage\":{\"input_tokens\":50,\"output_tokens\":25}}}"
        try? Data(streamPayload.utf8).write(to: streamFile)
        let streamedSummary = AIActivityLogic.parseClaudeJSONLUsage(fileURL: streamFile, since: now, chunkSize: 17, maxLineBytes: 300)
        precondition(
            streamedSummary.inputTokens == 1050 && streamedSummary.outputTokens == 225 && streamedSummary.totalTokens == 1675,
            "Streaming Claude JSONL across 17-byte chunks mismatch: got \(streamedSummary.totalTokens)"
        )
        precondition(summary.estimatedCostUSD > 0, "Claude JSONL cost must be positive")

        // Priority with active AI work
        let resolvedAI = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: true,
            hasActiveAIWork: true,
            isMemoryAlertActive: true,
            isMusicPlaying: true
        )
        precondition(resolvedAI == .compact(.ai), "Active AI work must precede Memory & Music")
    }

    private static func checkHardwareStatusAndRestingEyesLogic() {
        let unplugged = BatteryStatus(percentage: 64, isCharging: false, isPluggedIn: false, timeToFullMinutes: nil)
        let plugged = BatteryStatus(percentage: 64, isCharging: true, isPluggedIn: true, timeToFullMinutes: 42)
        precondition(plugged.formattedETA == "42m to full", "Battery ETA minute formatting mismatch")
        precondition(BatteryStatus(percentage: 50, isCharging: true, isPluggedIn: true, timeToFullMinutes: 75).formattedETA == "1h 15m to full", "Battery ETA hour formatting mismatch")
        precondition(BatteryStatus(percentage: 100, isCharging: false, isPluggedIn: true, timeToFullMinutes: 0).formattedETA == nil, "Zero ETA should be nil")

        precondition(!HardwareStatusLogic.shouldTriggerChargingCard(previous: nil, current: plugged), "Initial baseline must not trigger charging card")
        precondition(HardwareStatusLogic.shouldTriggerChargingCard(previous: unplugged, current: plugged), "Unplugged -> plugged must trigger charging card")
        precondition(!HardwareStatusLogic.shouldTriggerChargingCard(previous: plugged, current: plugged), "Already charging must not retrigger")

        precondition(HardwareStatusLogic.isAirPodsName("Budiman's AirPods Pro"), "AirPods detection mismatch")
        precondition(HardwareStatusLogic.isLikelyHeadphoneDevice(name: "WH-1000XM5", isBluetooth: true, isWiredHeadphonePort: false), "Bluetooth headset should be accepted")
        precondition(!HardwareStatusLogic.isLikelyHeadphoneDevice(name: "MacBook Pro Speakers", isBluetooth: false, isWiredHeadphonePort: false), "Built-in speakers must be excluded")
        precondition(HardwareStatusLogic.isLikelyHeadphoneDevice(name: "External Headphones", isBluetooth: false, isWiredHeadphonePort: true), "Wired headphone jack must be accepted")

        let airpods = HeadphoneStatus(name: "AirPods Pro", batteryPercent: 82, isAirPods: true)
        precondition(!HardwareStatusLogic.shouldTriggerHeadphoneCard(previousDeviceName: nil, current: airpods), "Initial audio baseline must not trigger card")
        precondition(HardwareStatusLogic.shouldTriggerHeadphoneCard(previousDeviceName: "MacBook Pro Speakers", current: airpods), "Switching to headphones must trigger card")
        precondition(!HardwareStatusLogic.shouldTriggerHeadphoneCard(previousDeviceName: "AirPods Pro", current: airpods), "Same device must not retrigger")

        let geometry = NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            auxiliaryTopLeftArea: CGRect(x: 0, y: 944, width: 656, height: 38),
            auxiliaryTopRightArea: CGRect(x: 856, y: 944, width: 656, height: 38)
        )
        precondition(IdleAppearance.allCases.count == 6, "IdleAppearance must expose Off, Eyes, Cat, Dog, Wave, and Horizon")
        precondition(!IdleAppearance.off.isVisible && IdleAppearance.cat.isVisible && IdleAppearance.horizon.isVisible, "Only Off hides the idle mini-chin")
        precondition(IdleAppearance.cat.isSideWing && IdleAppearance.dog.isSideWing && !IdleAppearance.eyes.isSideWing, "Cat and Dog use single-row side wings")
        precondition(!IdleAppearance.cat.usesBottomChin && IdleAppearance.eyes.usesBottomChin, "Only non-wing visible idle styles use bottom chin")
        precondition(IdleNotchWidth.allCases.count == 2, "IdleNotchWidth must expose Compact and Full")
        precondition(NotchThemePreset.allCases.count == 5, "NotchThemePreset must expose 5 presets")
        precondition(NotchThemePreset.pureWhite.isLight && NotchThemePreset.sakuraBlush.isLight, "Light theme flags mismatch")
        precondition(!NotchThemePreset.obsidian.isLight && !NotchThemePreset.midnight.isLight && !NotchThemePreset.roseVelvet.isLight, "Dark theme flags mismatch")
        precondition(NotchThemePreset.resolved(for: .idle, selected: .pureWhite) == .obsidian, "Idle notch must keep Obsidian black")
        precondition(NotchThemePreset.resolved(for: .compact(.music), selected: .sakuraBlush) == .obsidian, "Compact notch must keep Obsidian black")
        precondition(NotchThemePreset.resolved(for: .expanded, selected: .pureWhite) == .pureWhite, "Expanded notch must apply selected theme")
        precondition(DisplayPreference.allCases.count == 3, "DisplayPreference must expose Built-in, Primary, and Follow Cursor")

        let monitorFrames = [
            CGRect(x: 0, y: 0, width: 2560, height: 1440),
            CGRect(x: -1512, y: 0, width: 1512, height: 982)
        ]
        precondition(
            NotchGeometry.resolveScreenIndex(frames: monitorFrames, notchedIndices: [1], preference: .builtInNotch, cursor: CGPoint(x: 100, y: 100)) == 1,
            "Built-in preference must choose the notched screen"
        )
        precondition(
            NotchGeometry.resolveScreenIndex(frames: monitorFrames, notchedIndices: [1], preference: .primary, cursor: CGPoint(x: -400, y: 100)) == 0,
            "Primary preference must choose origin .zero screen"
        )
        precondition(
            NotchGeometry.resolveScreenIndex(frames: monitorFrames, notchedIndices: [1], preference: .followCursor, cursor: CGPoint(x: -300, y: 500)) == 1,
            "Follow cursor must track cursor onto secondary display"
        )
        precondition(
            NotchGeometry.resolveScreenIndex(frames: monitorFrames, notchedIndices: [1], preference: .followCursor, cursor: CGPoint(x: 400, y: 500)) == 0,
            "Follow cursor must track cursor onto primary display"
        )

        let eyesIdle = geometry.shellSize(for: .idle, idleAppearance: .eyes)
        precondition(eyesIdle.height == geometry.notchSafeTopHeight + 20, "Bottom-chin idle must extend 20pt below hardware camera")
        precondition(geometry.earPadding(for: .idle, idleAppearance: .eyes, idleWidth: .compact) == 0, "Compact idle mini-chin sits flush with camera top without side ears")
        precondition(geometry.earPadding(for: .idle, idleAppearance: .eyes, idleWidth: .full) == NotchGeometry.horizontalPadding, "Full idle width includes concave side ears")
        precondition(geometry.earPadding(for: .idle, idleAppearance: .off, idleWidth: .full) == 0, "Flush Off idle must have zero ear padding")
        precondition(geometry.bottomRadius(for: .idle, idleAppearance: .eyes, idleWidth: .compact) == 12, "Compact idle chin must use 12pt bottom radius")
        precondition(geometry.bottomRadius(for: .idle, idleAppearance: .eyes, idleWidth: .full) == 16, "Full idle width must use 16pt bottom radius")
        precondition(geometry.taperedChinInset(for: .idle, idleAppearance: .eyes, idleWidth: .compact) > 40, "Compact tapered idle chin must inset cleanly from hardware camera edges")
        precondition(geometry.taperedChinInset(for: .idle, idleAppearance: .eyes, idleWidth: .full) == 0, "Full idle width has zero tapered inset")
        precondition(geometry.taperedChinInset(for: .expanded, idleAppearance: .eyes) == 0, "Expanded shell never uses tapered chin inset")

        let catSize = geometry.shellSize(for: .idle, idleAppearance: .cat)
        let catHit = geometry.hitRectInPanel(for: .idle, idleAppearance: .cat)
        let dogHit = geometry.hitRectInPanel(for: .idle, idleAppearance: .dog)
        precondition(catSize.height == geometry.hardwareNotchSize.height, "Side-wing Cat must match camera height on a single row")
        precondition(geometry.leftLeadingInset(for: .idle, idleAppearance: .cat) == 0, "Symmetrical Cat uses both left and right wings")
        precondition(catHit.minX <= 0.5, "Symmetrical Cat hit rect should span both wings")
        precondition(geometry.leftLeadingInset(for: .idle, idleAppearance: .dog) == 0, "Symmetrical Dog uses both left and right wings")
        precondition(dogHit.minX <= 0.5, "Symmetrical Dog hit rect should span both wings")

        let rightWingShape = NotchShellShape(
            topEarRadius: NotchGeometry.earWidth,
            bottomCornerRadius: geometry.bottomRadius(for: .idle, idleAppearance: .dog),
            leftLeadingInset: NotchGeometry.sideWingSlotWidth
        )
        let rightWingPath = rightWingShape.path(in: CGRect(origin: .zero, size: catSize))
        precondition(!rightWingPath.isEmpty && rightWingPath.boundingRect.minX >= NotchGeometry.sideWingSlotWidth - 0.5, "Right-wing shape must stay flush right of left inset")

        var taperedShape = NotchShellShape(
            topEarRadius: 0,
            bottomCornerRadius: geometry.bottomRadius(for: .idle, idleAppearance: .eyes),
            taperedChinInset: geometry.taperedChinInset(for: .idle, idleAppearance: .eyes),
            cameraHeight: geometry.notchSafeTopHeight
        )
        taperedShape.animatableData = .init(.init(4, 13), .init(36, 0))
        precondition(taperedShape.taperedChinInset == 36, "NotchShellShape animatableData must drive taperedChinInset")
        let taperedPath = taperedShape.path(in: CGRect(origin: .zero, size: eyesIdle))
        precondition(!taperedPath.isEmpty, "Tapered mini-chin shape must produce a valid path")

        let bat35 = BatteryStatus(percentage: 35, isCharging: false, isPluggedIn: false, timeToFullMinutes: nil)
        let bat20 = BatteryStatus(percentage: 20, isCharging: false, isPluggedIn: false, timeToFullMinutes: nil)
        let bat19 = BatteryStatus(percentage: 19, isCharging: false, isPluggedIn: false, timeToFullMinutes: nil)
        let bat10 = BatteryStatus(percentage: 10, isCharging: false, isPluggedIn: false, timeToFullMinutes: nil)
        let bat10Charging = BatteryStatus(percentage: 10, isCharging: true, isPluggedIn: true, timeToFullMinutes: 60)

        let launchLow = HardwareStatusLogic.lowBatteryAlertToTrigger(previous: nil, current: bat20, lastAlertedThreshold: nil)
        precondition(launchLow.level == nil && launchLow.nextAlertedThreshold == 20, "Launch at 20% must seed silently without flashing")

        let cross20 = HardwareStatusLogic.lowBatteryAlertToTrigger(previous: bat35, current: bat20, lastAlertedThreshold: nil)
        precondition(cross20.level == .warning && cross20.nextAlertedThreshold == 20, "Dropping to 20% must trigger warning")

        let repeat19 = HardwareStatusLogic.lowBatteryAlertToTrigger(previous: bat20, current: bat19, lastAlertedThreshold: 20)
        precondition(repeat19.level == nil && repeat19.nextAlertedThreshold == 20, "Staying in warning band must not re-alert")

        let cross10 = HardwareStatusLogic.lowBatteryAlertToTrigger(previous: bat19, current: bat10, lastAlertedThreshold: 20)
        precondition(cross10.level == .critical && cross10.nextAlertedThreshold == 10, "Dropping to 10% must escalate to critical")

        let pluggedReset = HardwareStatusLogic.lowBatteryAlertToTrigger(previous: bat10, current: bat10Charging, lastAlertedThreshold: 10)
        precondition(pluggedReset.level == nil && pluggedReset.nextAlertedThreshold == nil, "Charging must suppress alert and reset threshold")

        let hpWarn = HardwareStatusLogic.headphoneLowBatteryAlertToTrigger(deviceName: "AirPods Pro", batteryPercent: 18, lastDeviceName: "AirPods Pro", lastAlertedThreshold: nil)
        precondition(hpWarn.level == .warning && hpWarn.nextAlertedThreshold == 20, "Headphone 18% must trigger warning")
        let hpRepeat = HardwareStatusLogic.headphoneLowBatteryAlertToTrigger(deviceName: "AirPods Pro", batteryPercent: 15, lastDeviceName: hpWarn.nextDeviceName, lastAlertedThreshold: hpWarn.nextAlertedThreshold)
        precondition(hpRepeat.level == nil, "Headphone 15% after 18% must not spam")
        let hpCritical = HardwareStatusLogic.headphoneLowBatteryAlertToTrigger(deviceName: "AirPods Pro", batteryPercent: 10, lastDeviceName: hpRepeat.nextDeviceName, lastAlertedThreshold: hpRepeat.nextAlertedThreshold)
        precondition(hpCritical.level == .critical && hpCritical.nextAlertedThreshold == 10, "Headphone 10% must escalate to critical")
    }

    private static func checkUpdateLogic() {
        precondition(UpdateLogic.isNewer(latest: "v1.3.0", than: "1.2.0"), "Minor bump must be newer")
        precondition(UpdateLogic.isNewer(latest: "1.10.0", than: "1.2.0"), "Multi-digit semantic version comparison must beat lexical order")
        precondition(UpdateLogic.isNewer(latest: "2.0.0", than: "1.9.9"), "Major bump must be newer")
        precondition(!UpdateLogic.isNewer(latest: "v1.2.0", than: "1.2.0"), "Same version must not be newer")
        precondition(!UpdateLogic.isNewer(latest: "1.2", than: "1.2.0"), "Zero-padded equal versions must not be newer")
        precondition(!UpdateLogic.isNewer(latest: "1.1.9", than: "1.2.0"), "Older version must not be newer")
        precondition(!UpdateLogic.isNewer(latest: "latest", than: "1.2.0"), "Non-numeric version must be rejected")

        let validJSON = """
        {
          "tag_name": "v1.3.0",
          "html_url": "https://github.com/budimansusanto777/floqy/releases/tag/v1.3.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Floqy-1.3.0.dmg",
              "digest": "sha256:D4E571439907EA45B792D60C261540B4FAAC1D8004058EAAB38FACDCCD99F871",
              "browser_download_url": "https://github.com/budimansusanto777/floqy/releases/download/v1.3.0/Floqy-1.3.0.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        let parsed = UpdateLogic.parseLatestRelease(from: validJSON)
        precondition(parsed?.version == "1.3.0", "Parsed release version mismatch")
        precondition(parsed?.dmgURL?.lastPathComponent == "Floqy-1.3.0.dmg", "Parsed DMG URL mismatch")
        precondition(
            parsed?.dmgSHA256 == "d4e571439907ea45b792d60c261540b4faac1d8004058eaab38facdccd99f871",
            "Parsed SHA-256 digest should normalize to 64 lowercase hex characters"
        )
        precondition(UpdateLogic.parseSHA256Digest("sha256:abcd") == nil, "Short SHA-256 digest must be rejected")
        precondition(UpdateLogic.parseSHA256Digest("sha256:" + String(repeating: "z", count: 64)) == nil, "Non-hex SHA-256 digest must be rejected")

        let noAssetJSON = """
        {
          "tag_name": "v1.3.1",
          "html_url": "https://github.com/budimansusanto777/floqy/releases/tag/v1.3.1",
          "draft": false,
          "prerelease": false,
          "assets": []
        }
        """.data(using: .utf8)!
        let parsedNoAsset = UpdateLogic.parseLatestRelease(from: noAssetJSON)
        precondition(parsedNoAsset != nil && parsedNoAsset?.dmgURL == nil, "Release without DMG should fall back to releaseURL")

        let prereleaseJSON = """
        {
          "tag_name": "v1.4.0-beta.1",
          "html_url": "https://github.com/budimansusanto777/floqy/releases/tag/v1.4.0-beta.1",
          "draft": false,
          "prerelease": true,
          "assets": []
        }
        """.data(using: .utf8)!
        precondition(UpdateLogic.parseLatestRelease(from: prereleaseJSON) == nil, "Prereleases must be ignored")

        let spoofedURLJSON = """
        {
          "tag_name": "v9.9.9",
          "html_url": "https://evil.example.com/floqy",
          "draft": false,
          "prerelease": false,
          "assets": []
        }
        """.data(using: .utf8)!
        precondition(UpdateLogic.parseLatestRelease(from: spoofedURLJSON) == nil, "Non-GitHub release URL must be rejected")

        let spoofedAssetJSON = """
        {
          "tag_name": "v1.3.2",
          "html_url": "https://github.com/budimansusanto777/floqy/releases/tag/v1.3.2",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Floqy-1.3.2.dmg",
              "browser_download_url": "http://github.com/budimansusanto777/floqy/releases/download/v1.3.2/Floqy-1.3.2.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedSpoofedAsset = UpdateLogic.parseLatestRelease(from: spoofedAssetJSON)
        precondition(parsedSpoofedAsset != nil && parsedSpoofedAsset?.dmgURL == nil && parsedSpoofedAsset?.dmgSHA256 == nil, "Insecure HTTP DMG URL must be rejected")

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("FloqyUpdateCheck-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let helloFile = tempRoot.appendingPathComponent("hello.txt")
        try? Data("hello".utf8).write(to: helloFile)
        let helloSHA = try? UpdateLogic.sha256Hex(of: helloFile)
        precondition(
            helloSHA == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
            "Streaming SHA-256 hash mismatch"
        )

        precondition(
            UpdateLogic.canSelfInstall(bundleURL: URL(fileURLWithPath: "/Applications/Floqy.app"), isWritable: true),
            "Writable /Applications/Floqy.app must allow self-install"
        )
        precondition(
            !UpdateLogic.canSelfInstall(bundleURL: URL(fileURLWithPath: "/Applications/Floqy.app"), isWritable: false),
            "Read-only bundle must block self-install"
        )
        precondition(
            !UpdateLogic.canSelfInstall(bundleURL: URL(fileURLWithPath: "/Volumes/Floqy/Floqy.app"), isWritable: true),
            "Mounted /Volumes bundle must block self-install"
        )
        precondition(
            !UpdateLogic.canSelfInstall(bundleURL: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/123/d/Floqy.app"), isWritable: true),
            "AppTranslocation bundle must block self-install"
        )
        precondition(
            !UpdateLogic.canSelfInstall(bundleURL: URL(fileURLWithPath: "/Users/test/Floqy"), isWritable: true),
            "Non-.app binary must block self-install"
        )

        let stagedApp = tempRoot.appendingPathComponent("Floqy.app", isDirectory: true)
        let macOSDir = stagedApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try? fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        let plistDict: [String: Any] = [
            "CFBundleIdentifier": "com.budimansusanto777.floqy",
            "CFBundleExecutable": "Floqy"
        ]
        if let plistData = try? PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0) {
            try? plistData.write(to: stagedApp.appendingPathComponent("Contents/Info.plist"))
        }
        let execURL = macOSDir.appendingPathComponent("Floqy")
        try? Data("#!/bin/sh\n".utf8).write(to: execURL)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
        precondition(UpdateLogic.validateStagedAppBundle(at: stagedApp), "Valid staged bundle must pass validation")
        precondition(!UpdateLogic.validateStagedAppBundle(at: stagedApp, expectedBundleID: "com.other.app"), "Mismatched bundle ID must fail validation")

        let evilBundle = tempRoot.appendingPathComponent("Evil.app", isDirectory: true)
        try? fm.createDirectory(at: evilBundle.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        let evilPlist: [String: Any] = [
            "CFBundleIdentifier": "com.budimansusanto777.floqy",
            "CFBundleExecutable": "../../../../bin/sh"
        ]
        if let evilData = try? PropertyListSerialization.data(fromPropertyList: evilPlist, format: .xml, options: 0) {
            try? evilData.write(to: evilBundle.appendingPathComponent("Contents/Info.plist"))
        }
        precondition(!UpdateLogic.validateStagedAppBundle(at: evilBundle), "Path traversal CFBundleExecutable must fail validation")
        precondition(
            UpdateLogic.isTrustedGitHubURL(URL(string: "https://github.com/budimansusanto777/floqy/releases/tag/v1.4.1")!)
                && !UpdateLogic.isTrustedGitHubURL(URL(string: "https://github.com/attacker/floqy/releases/download/v9/evil.dmg")!),
            "Updater must allow only this repository"
        )
        precondition(
            UpdateLogic.isTrustedDownloadRedirectURL(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/123")!)
                && !UpdateLogic.isTrustedDownloadRedirectURL(URL(string: "https://evil.example.com/Floqy.dmg")!),
            "Updater redirect validation failed"
        )

        let updateAlertSize = NotchGeometry(screen: nil).shellSize(for: .alert(.updating(version: "1.3.0")))
        precondition(updateAlertSize.width == 396 && updateAlertSize.height >= 80, "Update alert shell dimensions mismatch")

        let checkNow = Date(timeIntervalSince1970: 1_000_000)
        precondition(UpdateLogic.shouldAutoCheckForUpdates(lastCheckedAt: nil, now: checkNow), "Nil lastCheckedAt must trigger auto check")
        precondition(
            !UpdateLogic.shouldAutoCheckForUpdates(lastCheckedAt: checkNow.addingTimeInterval(-23 * 3600), now: checkNow),
            "23h elapsed must skip daily auto check"
        )
        precondition(
            UpdateLogic.shouldAutoCheckForUpdates(lastCheckedAt: checkNow.addingTimeInterval(-24 * 3600), now: checkNow),
            "24h elapsed must trigger daily auto check"
        )
        precondition(
            !UpdateLogic.shouldAutoCheckForUpdates(lastCheckedAt: checkNow.addingTimeInterval(600), now: checkNow),
            "Future lastCheckedAt must skip daily auto check"
        )
    }

    private static func checkShortcutAndMirrorLogic() {
        let toggleDefault = ShortcutLogic.defaultBindings[.toggleNotch]
        precondition(toggleDefault?.displayString == "⌘ ⇧ Space", "Default toggle shortcut display mismatch")
        precondition(toggleDefault?.isValid == true, "Default toggle shortcut must be valid")

        let boardDefault = ShortcutLogic.defaultBindings[.openBoard]
        precondition(boardDefault?.displayString == "⌘ ⇧ V", "Default clipboard shortcut display mismatch")

        let bareKey = GlobalShortcut(keyCode: 49, carbonModifiers: 0)
        precondition(!bareKey.isValid, "Bare key without modifiers must be rejected")

        let shiftOnlyKey = GlobalShortcut(keyCode: 0, carbonModifiers: GlobalShortcut.shiftMask)
        precondition(!shiftOnlyKey.isValid, "Shift-only shortcut must be rejected")

        let optionNote = GlobalShortcut(keyCode: 45, carbonModifiers: GlobalShortcut.optionMask)
        precondition(optionNote.isValid && optionNote.displayString == "⌥ N", "Option+N shortcut formatting mismatch")

        precondition(
            ShortcutLogic.conflictAction(for: boardDefault!, excluding: .quickNote, in: ShortcutLogic.defaultBindings) == .openBoard,
            "Duplicate shortcut conflict must be detected"
        )
        precondition(
            ShortcutLogic.conflictAction(for: boardDefault!, excluding: .openBoard, in: ShortcutLogic.defaultBindings) == nil,
            "Self binding should not report a conflict"
        )

        if let encoded = try? JSONEncoder().encode(ShortcutLogic.defaultBindings),
           let decoded = try? JSONDecoder().decode([ShortcutAction: GlobalShortcut].self, from: encoded) {
            precondition(decoded == ShortcutLogic.defaultBindings, "Shortcut bindings Codable round-trip mismatch")
        } else {
            preconditionFailure("Failed Codable round-trip for shortcut bindings")
        }

        let geometry = NotchGeometry(screen: nil)
        let mirrorSize = geometry.shellSize(
            for: .alert(.cameraMirror)
        )
        let expandedSize = geometry.shellSize(for: .expanded)
        precondition(mirrorSize.width == expandedSize.width && mirrorSize.height >= 260, "Camera mirror alert shell dimensions mismatch")
        precondition(ShortcutAction.cameraMirror.hotKeyID == 5 && ShortcutAction(hotKeyID: 5) == .cameraMirror, "Camera mirror shortcut action ID mismatch")
    }

    private static func checkDualSlotCompactLogic() {
        let activeThree = CompactActivity.activeActivities(
            hasMeetingHeadsUp: false,
            pomodoroRunning: true,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: true,
            hasActiveAIWork: true,
            isMemoryAlertActive: false,
            isMusicPlaying: true
        )
        precondition(activeThree == [.pomodoro, .ai, .music], "Active priority order mismatch")

        let noDuplicatePaused = CompactActivity.activeActivities(
            hasMeetingHeadsUp: false,
            pomodoroRunning: true,
            pomodoroPaused: true,
            showPausedPomodoroInNotch: true,
            hasActiveAIWork: false,
            isMemoryAlertActive: false,
            isMusicPlaying: false
        )
        precondition(noDuplicatePaused == [.pomodoro], "Running pomodoro must not duplicate paused entry")

        let single = CompactActivity.dualSlotLayout(active: [.music])
        precondition(single == CompactDualSlotLayout(left: .music, right: nil, hidden: []) && single?.isDual == false, "Single active item must not enter dual mode")

        let twoWithMusic = CompactActivity.dualSlotLayout(active: [.pomodoro, .music])
        precondition(twoWithMusic == CompactDualSlotLayout(left: .music, right: .pomodoro, hidden: []) && twoWithMusic?.isDual == true, "Dual mode with music should anchor music left")

        let twoNoMusic = CompactActivity.dualSlotLayout(active: [.pomodoro, .ai])
        precondition(twoNoMusic == CompactDualSlotLayout(left: .pomodoro, right: .ai, hidden: []), "Dual mode without music should place top two")

        let threeOffset0 = CompactActivity.dualSlotLayout(active: activeThree, overflowOffset: 0)
        precondition(threeOffset0 == CompactDualSlotLayout(left: .music, right: .pomodoro, hidden: [.ai]), "3-active offset 0 mismatch")

        let threeOffset1 = CompactActivity.dualSlotLayout(active: activeThree, overflowOffset: 1)
        precondition(threeOffset1 == CompactDualSlotLayout(left: .music, right: .ai, hidden: [.pomodoro]), "3-active offset 1 cycle mismatch")

        let threeOffset2 = CompactActivity.dualSlotLayout(active: activeThree, overflowOffset: 2)
        precondition(threeOffset2 == threeOffset0, "3-active offset 2 should wrap back")

        let threeNegOffset = CompactActivity.dualSlotLayout(active: activeThree, overflowOffset: -1)
        precondition(threeNegOffset == threeOffset1, "Negative offset should wrap cleanly")

        precondition(CompactActivity.music.targetTab == .home, "Music targetTab mismatch")
        precondition(CompactActivity.meeting.targetTab == .home, "Meeting targetTab mismatch")
        precondition(CompactActivity.pomodoro.targetTab == .notes, "Pomodoro targetTab mismatch")
        precondition(CompactActivity.ai.targetTab == .ai, "AI targetTab mismatch")
        precondition(CompactActivity.memory.targetTab == .system, "Memory targetTab mismatch")

        let compactPanel = CGRect(x: 500, y: 944, width: 448, height: 40)
        let gapWidth: CGFloat = 212
        precondition(
            NotchGeometry.isPointInRightCompactZone(point: CGPoint(x: 910, y: 960), panelFrame: compactPanel, centerGapWidth: gapWidth),
            "Point inside right compact wing must be detected"
        )
        precondition(
            !NotchGeometry.isPointInRightCompactZone(point: CGPoint(x: 724, y: 960), panelFrame: compactPanel, centerGapWidth: gapWidth),
            "Center notch camera area must not count as right control zone"
        )
        precondition(
            !NotchGeometry.isPointInRightCompactZone(point: CGPoint(x: 560, y: 960), panelFrame: compactPanel, centerGapWidth: gapWidth),
            "Left wing must not count as right control zone"
        )
        precondition(
            !NotchGeometry.isPointInRightCompactZone(point: CGPoint(x: 910, y: 920), panelFrame: compactPanel, centerGapWidth: gapWidth),
            "Point outside panel frame must return false"
        )
        precondition(
            NotchGeometry.isPointInLeftCompactZone(point: CGPoint(x: 560, y: 960), panelFrame: compactPanel, centerGapWidth: gapWidth),
            "Point inside left compact wing must be detected"
        )
        precondition(
            !NotchGeometry.isPointInLeftCompactZone(point: CGPoint(x: 910, y: 960), panelFrame: compactPanel, centerGapWidth: gapWidth),
            "Right wing must not count as left control zone"
        )
    }

    private static func checkTerminalSessionLogic() {
        let f = TerminalSessionLogic.fieldSeparator
        let r = TerminalSessionLogic.rowSeparator
        let raw = [
            ["101", "1", "/dev/ttys001", "API Server", "floqy-api", "1", "login,-zsh,node"].joined(separator: f),
            ["101", "1", "/dev/ttys001", "Duplicate", "dup", "0", "zsh"].joined(separator: f),
            ["102", "2", "/dev/ttys002", "", "Documents — -zsh", "0", "login,-zsh"].joined(separator: f),
            ["bad-row"].joined(separator: f)
        ].joined(separator: r)

        let parsed = TerminalSessionLogic.parseTerminalSnapshot(raw)
        precondition(parsed.count == 2, "Expected 2 unique valid terminal sessions, got \(parsed.count)")
        precondition(parsed[0].displayName == "API Server", "Custom title must take priority")
        precondition(parsed[0].activeProcessLabel == "node", "Expected active process 'node', got \(parsed[0].activeProcessLabel)")
        precondition(parsed[0].isBusy, "Busy flag mismatch")

        precondition(parsed[1].displayName == "Documents — -zsh", "Window title fallback mismatch")
        precondition(parsed[1].activeProcessLabel == "-zsh", "Shell fallback mismatch: \(parsed[1].activeProcessLabel)")

        let escaped = TerminalSessionLogic.escapeAppleScriptString("API \"v2\"\\n\nline")
        precondition(escaped == "API \\\"v2\\\"\\\\n line", "AppleScript escaping mismatch: \(escaped)")

        let termURL = URL(string: "floqy://terminal?cmd=swift%20build&status=0&duration=24&app=Apple_Terminal")!
        let parsedTerm = TerminalSessionLogic.parseTerminalURL(termURL, expectedToken: "abc123")
        precondition(parsedTerm == nil, "Terminal URL missing required token must be rejected")
        let authedTermURL = URL(string: "floqy://terminal?cmd=swift%20build&status=0&duration=24&app=Apple_Terminal&token=abc123")!
        let parsedAuthedTerm = TerminalSessionLogic.parseTerminalURL(authedTermURL, expectedToken: "abc123")
        precondition(
            parsedAuthedTerm == TerminalCommandEvent(command: "swift build", exitCode: 0, durationSeconds: 24, appName: "Apple_Terminal")
                && parsedAuthedTerm?.succeeded == true,
            "Terminal URL parsing with valid token mismatch"
        )
        let failTerm = TerminalSessionLogic.parseTerminalURL(URL(string: "floqy://terminal?cmd=pytest&status=1&duration=18")!)
        precondition(failTerm?.succeeded == false && failTerm?.exitCode == 1, "Failed terminal command mismatch")
        precondition(TerminalSessionLogic.parseTerminalURL(URL(string: "floqy://terminal?cmd=&duration=20")!) == nil, "Empty terminal command must be ignored")

        precondition(
            AIActivityLogic.parseIncomingURL(URL(string: "floqy://ai?agent=antigravity&state=done")!, expectedToken: "tok123") == nil
                && AIActivityLogic.parseIncomingURL(URL(string: "floqy://ai?agent=antigravity&state=done&token=tok123")!, expectedToken: "tok123") != nil,
            "AI incoming URL token check failed"
        )

        let baseRC = "export PATH=\"$HOME/bin:$PATH\""
        let installedOnce = TerminalSessionLogic.installZshHook(in: baseRC, token: "abc123")
        precondition(TerminalSessionLogic.isZshHookInstalled(in: installedOnce), "Zsh hook must detect as installed")
        let installedTwice = TerminalSessionLogic.installZshHook(in: installedOnce, token: "abc123")
        precondition(installedTwice == installedOnce, "Zsh hook install must be idempotent")
        let removedRC = TerminalSessionLogic.removeZshHook(from: installedTwice)
        precondition(removedRC == baseRC + "\n" && !TerminalSessionLogic.isZshHookInstalled(in: removedRC), "Zsh hook removal must restore original .zshrc")

        let syntaxCheck = Process()
        syntaxCheck.executableURL = URL(fileURLWithPath: "/bin/zsh")
        syntaxCheck.arguments = ["-n", "-c", TerminalSessionLogic.zshHookSnippet(token: "abc123")]
        try? syntaxCheck.run()
        syntaxCheck.waitUntilExit()
        precondition(syntaxCheck.terminationStatus == 0, "Generated zsh hook snippet failed zsh -n syntax check")

        let encodeProbe = """
        \(TerminalSessionLogic.zshHookSnippet(token: "abc123"))
        REPLY=""
        _floqy_urlencode 'git commit -m "fix [1] & 100%"'
        printf '%s' "$REPLY"
        """
        let encodeProc = Process()
        encodeProc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        encodeProc.arguments = ["-c", encodeProbe]
        let encodePipe = Pipe()
        encodeProc.standardOutput = encodePipe
        try? encodeProc.run()
        let encodedOut = String(data: encodePipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        encodeProc.waitUntilExit()
        precondition(
            encodedOut == "git%20commit%20-m%20%22fix%20%5B1%5D%20%26%20100%25%22",
            "Zsh urlencode check failed: \(encodedOut)"
        )

        let defaultShots = ScreenshotCatchLogic.screenshotDirectory(
            screencaptureLocation: nil,
            homeDirectory: URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        )
        precondition(defaultShots.path == "/Users/tester/Desktop", "Default screenshot dir mismatch")
        let customShots = ScreenshotCatchLogic.screenshotDirectory(
            screencaptureLocation: "~/Pictures/Shots",
            homeDirectory: URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        )
        precondition(customShots.lastPathComponent == "Shots", "Custom screenshot dir mismatch")
        precondition(ScreenshotCatchLogic.isCandidateScreenshotFilename("Screenshot 2026-11-29 at 13.05.11.png"), "EN screenshot must match")
        precondition(ScreenshotCatchLogic.isCandidateScreenshotFilename("Tangkapan Layar 2026-11-29 pukul 13.05.11.png"), "ID screenshot must match")
        precondition(ScreenshotCatchLogic.isCandidateScreenshotFilename("Screen Recording 2026-11-29 at 13.05.11.mov"), "Recording must match")
        precondition(!ScreenshotCatchLogic.isCandidateScreenshotFilename(".Screenshot 2026-11-29 at 13.05.11.png"), "Hidden temp screenshot must be ignored")
        precondition(!ScreenshotCatchLogic.isCandidateScreenshotFilename("random-photo.png"), "Random image must be ignored")

        let screenRect = CGRect(x: 0, y: 0, width: 1512, height: 982)
        precondition(
            !DisplayQuietLogic.isFullscreenOrScreenSharing(
                frontmostWindowBounds: [CGRect(x: 40, y: 38, width: 1200, height: 900)],
                hasMenuBarOnScreen: true,
                screenFrame: screenRect,
                notchHeight: 38,
                activeWindowOwners: ["Window Server", "Safari"]
            ),
            "Normal desktop window must not trigger quiet mode"
        )
        precondition(
            DisplayQuietLogic.isFullscreenOrScreenSharing(
                frontmostWindowBounds: [screenRect],
                hasMenuBarOnScreen: false,
                screenFrame: screenRect,
                notchHeight: 38,
                activeWindowOwners: ["Safari"]
            ),
            "Fullscreen window must trigger quiet mode"
        )
        precondition(
            DisplayQuietLogic.isFullscreenOrScreenSharing(
                frontmostWindowBounds: [CGRect(x: 0, y: 38, width: 1512, height: 944)],
                hasMenuBarOnScreen: false,
                screenFrame: screenRect,
                notchHeight: 38,
                activeWindowOwners: ["QuickTime Player"]
            ),
            "Notched fullscreen without menu bar must trigger quiet mode"
        )
        precondition(
            DisplayQuietLogic.isFullscreenOrScreenSharing(
                frontmostWindowBounds: [],
                hasMenuBarOnScreen: true,
                screenFrame: screenRect,
                notchHeight: 38,
                activeWindowOwners: ["ScreenSharingAgent", "Finder"]
            ),
            "ScreenSharingAgent must trigger quiet mode"
        )
    }

    private static func checkCaffeineLogic() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        precondition(CaffeineLogic.remainingSeconds(endsAt: nil, now: now) == nil, "Indefinite deadline has no remaining seconds")
        precondition(!CaffeineLogic.isExpired(endsAt: nil, now: now), "Indefinite deadline never expires")

        let endsIn90s = now.addingTimeInterval(90)
        precondition(CaffeineLogic.remainingSeconds(endsAt: endsIn90s, now: now) == 90, "Remaining seconds mismatch")
        precondition(!CaffeineLogic.isExpired(endsAt: endsIn90s, now: now), "Future deadline must not be expired")
        precondition(CaffeineLogic.isExpired(endsAt: now, now: now), "Equal deadline must count as expired")
        precondition(CaffeineLogic.isExpired(endsAt: now.addingTimeInterval(-1), now: now), "Past deadline must count as expired")

        precondition(CaffeineLogic.compactBadgeText(isActive: false, duration: .hours1, remainingSeconds: 3600) == "Off", "Inactive badge must be Off")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .indefinite, remainingSeconds: nil) == "∞", "Indefinite badge must be ∞")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .minutes30, remainingSeconds: 45) == "45s", "Sub-minute badge mismatch")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .minutes30, remainingSeconds: 1800) == "30m", "30m badge mismatch")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .hours1, remainingSeconds: 3540) == "59m", "59m badge mismatch")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .hours1, remainingSeconds: 3600) == "1h", "1h badge mismatch")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .hours2, remainingSeconds: 5400) == "1h30m", "1h30m badge mismatch")
        precondition(CaffeineLogic.compactBadgeText(isActive: true, duration: .hours2, remainingSeconds: 7200) == "2h", "2h badge mismatch")

        precondition(CompactActivity.caffeine.targetTab == .home, "Caffeine targetTab must be .home")

        let caffeineOnly = NotchMode.resolvedCollapsedMode(
            activeAlert: nil,
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: false,
            isMusicPlaying: false,
            isCaffeineActive: true
        )
        precondition(caffeineOnly == .compact(.caffeine), "Caffeine alone must show compact caffeine notch")

        let musicAndCaffeine = CompactActivity.activeActivities(
            hasMeetingHeadsUp: false,
            pomodoroRunning: false,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: false,
            isMusicPlaying: true,
            isCaffeineActive: true
        )
        let dualMusicCaffeine = CompactActivity.dualSlotLayout(active: musicAndCaffeine)
        precondition(
            dualMusicCaffeine?.left == .music && dualMusicCaffeine?.right == .caffeine,
            "Music + Caffeine dual-slot layout mismatch"
        )

        let threeWithCaffeine = CompactActivity.activeActivities(
            hasMeetingHeadsUp: false,
            pomodoroRunning: true,
            pomodoroPaused: false,
            showPausedPomodoroInNotch: false,
            isMusicPlaying: true,
            isCaffeineActive: true
        )
        let dualThree = CompactActivity.dualSlotLayout(active: threeWithCaffeine)
        precondition(
            dualThree?.left == .music && dualThree?.right == .pomodoro && dualThree?.hidden == [.caffeine],
            "Caffeine must have lowest priority behind Pomodoro and Music"
        )
    }

    private static func checkBluetoothGlanceLogic() {
        precondition(
            HardwareStatusLogic.classifyBluetoothDeviceKind(name: "Budiman's AirPods Pro", deviceClassMajor: 4, deviceClassMinor: 6) == .airpods,
            "AirPods classification mismatch"
        )
        precondition(
            HardwareStatusLogic.classifyBluetoothDeviceKind(name: "WH-1000XM5", deviceClassMajor: 4, deviceClassMinor: 6) == .headphones,
            "Headphones classification mismatch"
        )
        precondition(
            HardwareStatusLogic.classifyBluetoothDeviceKind(name: "JBL Flip", deviceClassMajor: 4, deviceClassMinor: 5) == .speaker,
            "Speaker classification mismatch"
        )
        precondition(
            HardwareStatusLogic.classifyBluetoothDeviceKind(name: "MX Master 3S", deviceClassMajor: 5, deviceClassMinor: 0x20) == .mouse,
            "Mouse classification mismatch"
        )
        precondition(
            HardwareStatusLogic.classifyBluetoothDeviceKind(name: "Keychron K2", deviceClassMajor: 5, deviceClassMinor: 0x10) == .keyboard,
            "Keyboard classification mismatch"
        )

        let records = [
            HIDBatteryRecord(
                product: "AirPods Pro",
                deviceAddress: "30-82-16-9C-03-96",
                batteryPercent: nil,
                leftPercent: 92,
                rightPercent: 85,
                casePercent: 64
            ),
            HIDBatteryRecord(
                product: "Magic Mouse",
                deviceAddress: "AA:BB:CC:DD:EE:FF",
                batteryPercent: 62,
                leftPercent: nil,
                rightPercent: nil,
                casePercent: nil
            )
        ]

        let podsBattery = HardwareStatusLogic.matchHIDBattery(
            records: records,
            deviceName: "Work Pods",
            deviceAddress: "30:82:16:9c:03:96"
        )
        precondition(podsBattery.badgePercent == 85, "Badge percent must pick minimum bud charge")
        precondition(podsBattery.formattedSummary == "L92% · R85% · C64%", "Split AirPods formatting mismatch")

        let mouseBattery = HardwareStatusLogic.matchHIDBattery(
            records: records,
            deviceName: "Magic Mouse",
            deviceAddress: ""
        )
        precondition(mouseBattery.badgePercent == 62 && mouseBattery.formattedSummary == "62%", "Single battery formatting mismatch")

        let airpodsDev = BluetoothDeviceStatus(
            address: "30-82-16-9c-03-96",
            name: "AirPods Pro",
            kind: .airpods,
            isConnected: true,
            battery: podsBattery
        )
        let sonyDev = BluetoothDeviceStatus(
            address: "11-22-33-44-55-66",
            name: "WH-1000XM5",
            kind: .headphones,
            isConnected: false,
            battery: .empty
        )
        let mouseDev = BluetoothDeviceStatus(
            address: "aa-bb-cc-dd-ee-ff",
            name: "Magic Mouse",
            kind: .mouse,
            isConnected: true,
            battery: mouseBattery
        )

        let sorted = HardwareStatusLogic.sortBluetoothDevices([sonyDev, mouseDev, airpodsDev])
        precondition(sorted.map(\.name) == ["AirPods Pro", "Magic Mouse", "WH-1000XM5"], "Connected devices must sort first alphabetically")

        precondition(
            HardwareStatusLogic.bluetoothTileBadgeText(isBluetoothEnabled: false, devices: sorted, activeHeadphone: nil) == "Off",
            "Disabled BT radio must show Off"
        )
        precondition(
            HardwareStatusLogic.bluetoothTileBadgeText(
                isBluetoothEnabled: true,
                devices: sorted,
                activeHeadphone: HeadphoneStatus(name: "AirPods Pro", batteryPercent: 88, isAirPods: true)
            ) == "88%",
            "Active headphone battery should take precedence on BT tile"
        )
        precondition(
            HardwareStatusLogic.bluetoothTileBadgeText(isBluetoothEnabled: true, devices: [mouseDev], activeHeadphone: nil) == "62%",
            "Connected peripheral battery should surface when no audio headphone is active"
        )
        precondition(
            HardwareStatusLogic.bluetoothTileBadgeText(isBluetoothEnabled: true, devices: [sonyDev], activeHeadphone: nil) == "BT",
            "All disconnected devices should fall back to BT"
        )
        precondition(
            HardwareStatusLogic.bluetoothTileSymbol(isBluetoothEnabled: false, devices: sorted, activeHeadphone: nil) == HardwareStatusLogic.bluetoothSymbolToken,
            "Disabled BT radio must use custom Bluetooth rune icon"
        )
        precondition(
            HardwareStatusLogic.bluetoothTileSymbol(isBluetoothEnabled: true, devices: [sonyDev], activeHeadphone: nil) == HardwareStatusLogic.bluetoothSymbolToken,
            "Disconnected BT tile must use custom Bluetooth rune icon"
        )

        let chargingMac = BatteryStatus(percentage: 84, isCharging: true, isPluggedIn: true, timeToFullMinutes: 42)
        precondition(
            HardwareStatusLogic.formatMacBatteryMenuLine(chargingMac) == "This Mac: 84% · Charging (42m to full)",
            "Charging Mac battery menu line mismatch"
        )
        precondition(
            HardwareStatusLogic.formatMacBatteryMenuLine(nil) == "This Mac: AC Power",
            "Desktop Mac fallback menu line mismatch"
        )
        precondition(
            HardwareStatusLogic.formatBluetoothMenuRow(airpodsDev) == "AirPods Pro  (L92% · R85% · C64%)",
            "Connected Bluetooth menu row formatting mismatch"
        )
        precondition(
            HardwareStatusLogic.formatBluetoothMenuRow(sonyDev) == "WH-1000XM5",
            "Disconnected Bluetooth menu row must omit empty battery"
        )
    }
}

private extension PomodoroState {
    mutating func toggleForCheck() {
        isRunning = true
    }
}
