// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Carbon.HIToolbox
import Combine
import QuartzCore
import ServiceManagement
import SwiftUI

struct MeetingHeadsUp: Equatable {
    let event: CalendarEventItem
    let minutesRemaining: Int
}

enum UpdateCheckStatus: Equatable {
    case idle
    case checking
    case upToDate(latestVersion: String)
    case updateAvailable(ReleaseInfo)
    case installing(progress: Double, stage: String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .installing:
            return true
        default:
            return false
        }
    }
}

/// Central coordinator for notch state, hover debounce, screen geometry, global hotkeys, and module services.
@MainActor
final class NotchManager: ObservableObject {
    private static let alertSoundsKey = "floqy.notifications.soundsEnabled"
    private static let showPausedPomodoroKey = "floqy.pomodoro.showPausedInNotch"
    private static let ramAlertEnabledKey = "floqy.system.ramAlertEnabled"
    private static let restingEyesEnabledKey = "floqy.notch.restingEyesEnabled"
    private static let idleAppearanceKey = "floqy.notch.idleAppearance"
    private static let idleWidthKey = "floqy.notch.idleWidth"
    private static let themePresetKey = "floqy.notch.themePreset"
    private static let displayPreferenceKey = "floqy.display.preference"
    private static let headphonesCardEnabledKey = "floqy.hardware.headphonesCardEnabled"
    private static let chargingCardEnabledKey = "floqy.hardware.chargingCardEnabled"
    private static let lowBatteryAlertsEnabledKey = "floqy.hardware.lowBatteryAlertsEnabled"
    private static let fullscreenQuietEnabledKey = "floqy.notch.fullscreenQuietEnabled"
    private static let lastUpdateCheckKey = "floqy.updates.lastAutoCheckAt"
    private static let lastNotifiedUpdateVersionKey = "floqy.updates.lastNotifiedVersion"
    private static let shortcutBindingsKey = "floqy.shortcuts.bindings"

    @Published var mode: NotchMode = .idle {
        didSet {
            NotchColors.activePreset = effectiveThemePreset
            music.setExpandedVisible(mode.isExpanded)
        }
    }
    @Published var activeTab: NotchTab = .home
    @Published var homeSubView: HomeSubView = .overview
    @Published var isShowingInlineSettings: Bool = false
    @Published var hoverToExpandEnabled: Bool = true
    @Published var alertSoundsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(alertSoundsEnabled, forKey: Self.alertSoundsKey)
        }
    }
    @Published var showPausedPomodoroInNotch: Bool {
        didSet {
            UserDefaults.standard.set(showPausedPomodoroInNotch, forKey: Self.showPausedPomodoroKey)
            syncCollapsedMode()
        }
    }
    @Published var ramAlertEnabled: Bool {
        didSet {
            UserDefaults.standard.set(ramAlertEnabled, forKey: Self.ramAlertEnabledKey)
            syncCollapsedMode()
        }
    }
    @Published var idleAppearance: IdleAppearance {
        didSet {
            UserDefaults.standard.set(idleAppearance.rawValue, forKey: Self.idleAppearanceKey)
            if case .idle = mode {
                applyPanelFrame(for: .idle, tab: activeTab, subView: homeSubView) {}
            }
        }
    }
    @Published var idleWidth: IdleNotchWidth {
        didSet {
            UserDefaults.standard.set(idleWidth.rawValue, forKey: Self.idleWidthKey)
            if case .idle = mode {
                applyPanelFrame(for: .idle, tab: activeTab, subView: homeSubView) {}
            }
        }
    }
    @Published var themePreset: NotchThemePreset {
        didSet {
            NotchColors.activePreset = effectiveThemePreset
            UserDefaults.standard.set(themePreset.rawValue, forKey: Self.themePresetKey)
        }
    }
    @Published var displayPreference: DisplayPreference {
        didSet {
            UserDefaults.standard.set(displayPreference.rawValue, forKey: Self.displayPreferenceKey)
            relocateToPreferredScreen()
            syncCursorScreenMonitor()
        }
    }
    @Published private(set) var launchAtLoginEnabled: Bool = false
    @Published private(set) var launchAtLoginNeedsApproval: Bool = false
    @Published private(set) var launchAtLoginError: String?
    var effectiveThemePreset: NotchThemePreset {
        NotchThemePreset.resolved(for: mode, selected: themePreset)
    }

    @Published var headphonesCardEnabled: Bool {
        didSet {
            UserDefaults.standard.set(headphonesCardEnabled, forKey: Self.headphonesCardEnabledKey)
        }
    }
    @Published var chargingCardEnabled: Bool {
        didSet {
            UserDefaults.standard.set(chargingCardEnabled, forKey: Self.chargingCardEnabledKey)
        }
    }
    @Published var lowBatteryAlertsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lowBatteryAlertsEnabled, forKey: Self.lowBatteryAlertsEnabledKey)
        }
    }
    @Published var fullscreenQuietEnabled: Bool {
        didSet {
            UserDefaults.standard.set(fullscreenQuietEnabled, forKey: Self.fullscreenQuietEnabledKey)
            refreshFullscreenQuietState()
            syncCollapsedMode()
        }
    }
    @Published private(set) var isFullscreenOrSharing: Bool = false
    var isQuietModeActive: Bool {
        fullscreenQuietEnabled && isFullscreenOrSharing
    }
    @Published var isEditingText: Bool = false
    @Published var isDragTargeted: Bool = false
    @Published var toastMessage: String?
    @Published private(set) var activeAlert: NotchAlert?
    @Published private(set) var idleHappyUntil: Date?
    @Published private(set) var meetingHeadsUp: MeetingHeadsUp?
    @Published private(set) var geometry: NotchGeometry
    @Published private(set) var updateStatus: UpdateCheckStatus = .idle
    @Published private(set) var shortcutBindings: [ShortcutAction: GlobalShortcut]
    @Published private(set) var activeCompactActivities: [CompactActivity] = []
    @Published private(set) var compactOverflowOffset: Int = 0
    @Published private(set) var isDisplayAsleep: Bool = false

    let music = MusicService()
    let calendar = CalendarService()
    let productivity = ProductivityService()
    let filesTray = FilesTrayService()
    let obsidian = ObsidianService()
    let clipboard = ClipboardService()
    let system = SystemMonitorService()
    let ai: AIService
    let terminal: TerminalService
    let hardware = HardwareStatusService()
    let cameraMirror = CameraMirrorService()
    let caffeine = CaffeineService()

    var onOpenFullSettings: (() -> Void)?

    private let hookToken: String

    private var panel: NotchPanel?
    private var updateTrackingRect: (() -> Void)?
    private var panelShrinkTask: Task<Void, Never>?
    private var hoverTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var alertAutoDismissTask: Task<Void, Never>?
    private var updateCheckTask: Task<Void, Never>?
    private var triggeredStartingMeetingIDs: Set<String> = []
    private(set) var isHoveringCompactControls: Bool = false
    private var isTrackingMenu: Bool = false
    private var isPresentingFilePicker: Bool = false
    private var cursorScreenMonitor: Any?
    private var lastCursorScreenCheck: CFTimeInterval = 0
    private var cancellables: Set<AnyCancellable> = []
    private var hotKeyRefs: [ShortcutAction: EventHotKeyRef] = [:]
    private var areHotKeysSuspended: Bool = false
    private var eventHandlerRef: EventHandlerRef?
    private var screenObserver: NSObjectProtocol?
    private var menuBeginObserver: NSObjectProtocol?
    private var menuEndObserver: NSObjectProtocol?
    private var workspaceSleepObservers: [NSObjectProtocol] = []
    private var distributedLockObservers: [NSObjectProtocol] = []
    private var workspaceFullscreenObservers: [NSObjectProtocol] = []
    private var screenParamObserver: NSObjectProtocol?
    private var fullscreenCheckTask: Task<Void, Never>?
    private var isScreenSleeping: Bool = false
    private var isScreenLocked: Bool = false
    private var lastNonExpandedMode: NotchMode = .idle

    init() {
        let token = HookTokenStore.loadOrCreateToken()
        self.hookToken = token
        self.ai = AIService(hookToken: token)
        self.terminal = TerminalService(hookToken: token)
        self.alertSoundsEnabled = UserDefaults.standard.object(forKey: Self.alertSoundsKey) as? Bool ?? true
        self.showPausedPomodoroInNotch = UserDefaults.standard.object(forKey: Self.showPausedPomodoroKey) as? Bool ?? true
        self.ramAlertEnabled = UserDefaults.standard.object(forKey: Self.ramAlertEnabledKey) as? Bool ?? true
        if let savedRaw = UserDefaults.standard.string(forKey: Self.idleAppearanceKey),
           let savedAppearance = IdleAppearance(rawValue: savedRaw) {
            self.idleAppearance = savedAppearance
        } else if let legacyEyes = UserDefaults.standard.object(forKey: Self.restingEyesEnabledKey) as? Bool,
                  !legacyEyes {
            self.idleAppearance = .off
        } else {
            self.idleAppearance = .eyes
        }
        if let savedWidthRaw = UserDefaults.standard.string(forKey: Self.idleWidthKey),
           let savedWidth = IdleNotchWidth(rawValue: savedWidthRaw) {
            self.idleWidth = savedWidth
        } else {
            self.idleWidth = .compact
        }
        let initialTheme: NotchThemePreset
        if let savedThemeRaw = UserDefaults.standard.string(forKey: Self.themePresetKey),
           let savedTheme = NotchThemePreset(rawValue: savedThemeRaw) {
            initialTheme = savedTheme
        } else {
            initialTheme = .obsidian
        }
        let initialDisplayPref: DisplayPreference
        if let savedDisplayRaw = UserDefaults.standard.string(forKey: Self.displayPreferenceKey),
           let savedDisplay = DisplayPreference(rawValue: savedDisplayRaw) {
            initialDisplayPref = savedDisplay
        } else {
            initialDisplayPref = .builtInNotch
        }
        self.displayPreference = initialDisplayPref
        self.themePreset = initialTheme
        self.headphonesCardEnabled = UserDefaults.standard.object(forKey: Self.headphonesCardEnabledKey) as? Bool ?? true
        self.chargingCardEnabled = UserDefaults.standard.object(forKey: Self.chargingCardEnabledKey) as? Bool ?? true
        self.lowBatteryAlertsEnabled = UserDefaults.standard.object(forKey: Self.lowBatteryAlertsEnabledKey) as? Bool ?? true
        self.fullscreenQuietEnabled = UserDefaults.standard.object(forKey: Self.fullscreenQuietEnabledKey) as? Bool ?? true
        if let savedShortcutsData = UserDefaults.standard.data(forKey: Self.shortcutBindingsKey),
           let decoded = try? JSONDecoder().decode([ShortcutAction: GlobalShortcut].self, from: savedShortcutsData) {
            self.shortcutBindings = decoded
        } else {
            self.shortcutBindings = ShortcutLogic.defaultBindings
        }
        self.geometry = NotchGeometry(screen: NotchGeometry.preferredScreen(for: initialDisplayPref))
        NotchColors.activePreset = NotchThemePreset.resolved(for: mode, selected: initialTheme)
        refreshLaunchAtLoginStatus()
    }

    deinit {
        if let cursorScreenMonitor {
            NSEvent.removeMonitor(cursorScreenMonitor)
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let menuBeginObserver {
            NotificationCenter.default.removeObserver(menuBeginObserver)
        }
        if let menuEndObserver {
            NotificationCenter.default.removeObserver(menuEndObserver)
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceSleepObservers + workspaceFullscreenObservers {
            workspaceCenter.removeObserver(observer)
        }
        if let screenParamObserver {
            NotificationCenter.default.removeObserver(screenParamObserver)
        }
        let distributedCenter = DistributedNotificationCenter.default()
        for observer in distributedLockObservers {
            distributedCenter.removeObserver(observer)
        }
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func start() {
        setupPanel()
        observeScreenChanges()
        observeMenuTracking()
        observeDisplaySleepAndLock()
        observeFullscreenAndScreenShare()
        syncCursorScreenMonitor()
        registerGlobalHotKeys()
        startServices()
    }

    func stop() {
        if let cursorScreenMonitor {
            NSEvent.removeMonitor(cursorScreenMonitor)
            self.cursorScreenMonitor = nil
        }
        hardware.stop()
        ai.stop()
        system.stop()
        music.stop()
        calendar.stop()
        clipboard.stop()
        filesTray.stopScreenshotWatcher()
        caffeine.stop()
    }

    private func startServices() {
        productivity.onPomodoroStarted = { [weak self] in
            self?.syncCollapsedMode()
        }
        productivity.onPomodoroStateChanged = { [weak self] in
            self?.syncCollapsedMode()
        }
        productivity.onPomodoroCompleted = { [weak self] in
            self?.triggerPomodoroCompletedAlert()
        }

        system.onStateChanged = { [weak self] in
            self?.syncCollapsedMode()
        }
        system.onNetworkAlert = { [weak self] kind in
            self?.triggerNetworkAlert(kind)
        }

        ai.onStateChanged = { [weak self] in
            self?.syncCollapsedMode()
        }
        ai.onAgentFinished = { [weak self] agent in
            self?.triggerAIFinishedAlert(agent: agent)
        }

        hardware.onHeadphonesConnected = { [weak self] status in
            self?.triggerHeadphonesConnectedAlert(status)
        }
        hardware.onChargingConnected = { [weak self] status in
            self?.triggerChargingConnectedAlert(status)
        }
        hardware.onLowBattery = { [weak self] status, level in
            self?.triggerLowBatteryAlert(percentage: status.percentage, isCritical: level.isCritical)
        }
        hardware.onHeadphoneLowBattery = { [weak self] status, level in
            self?.triggerHeadphoneLowBatteryAlert(status, isCritical: level.isCritical)
        }

        caffeine.onStateChanged = { [weak self] in
            self?.syncCollapsedMode()
        }
        caffeine.onExpired = { [weak self] in
            guard let self else { return }
            if self.mode.isExpanded {
                self.showToast("Keep Awake ended")
            }
        }

        music.$track
            .map { $0?.isPlaying == true }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.syncCollapsedMode()
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(calendar.$upcomingEvents, calendar.$now)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _ in
                self?.evaluateMeetingAlerts()
            }
            .store(in: &cancellables)

        music.start()
        calendar.start()
        clipboard.start()
        filesTray.onAutoCapturedScreenshot = { [weak self] _ in
            guard let self else { return }
            if self.mode.isExpanded {
                self.showToast("Screenshot added to Shelf")
            }
        }
        filesTray.startScreenshotWatcher()
        system.start()
        ai.start()
        hardware.start()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.checkForUpdatesIfDue()
        }
    }

    // MARK: - State Transitions

    func setMode(_ newMode: NotchMode) {
        hoverTask?.cancel()

        if case .alert(.cameraMirror) = mode, newMode != mode {
            cameraMirror.stop()
            if case .cameraMirror = activeAlert {
                activeAlert = nil
            }
        }

        if !newMode.isCompact {
            isHoveringCompactControls = false
        }
        if !newMode.isExpanded {
            lastNonExpandedMode = newMode
            isShowingInlineSettings = false
            if isEditingText {
                endTextInput()
            }
        }

        system.setSystemTabVisible(newMode.isExpanded && !isShowingInlineSettings && activeTab == .system)
        if newMode.isExpanded {
            calendar.refreshIfStale()
            if activeTab == .home {
                hardware.refreshBluetoothIfAuthorized()
            } else if activeTab == .files {
                filesTray.ensureScreenshotWatcherActive()
            }
            checkForUpdatesIfDue()
            maybeNotifyAvailableUpdate()
        }

        let effectiveSubView: HomeSubView = (newMode.isExpanded && isShowingInlineSettings) ? .overview : homeSubView
        applyPanelFrame(for: newMode, tab: activeTab, subView: effectiveSubView) {
            mode = newMode
        }
    }

    func setHomeSubView(_ subView: HomeSubView) {
        guard subView != homeSubView else { return }
        let effectiveSubView: HomeSubView = (mode.isExpanded && isShowingInlineSettings) ? .overview : subView
        applyPanelFrame(for: mode, tab: activeTab, subView: effectiveSubView) {
            homeSubView = subView
        }
    }

    func selectTab(_ tab: NotchTab) {
        if isEditingText && (tab != activeTab || isShowingInlineSettings) {
            endTextInput()
        }
        let targetMode: NotchMode = mode.isExpanded ? mode : .expanded
        system.setSystemTabVisible(targetMode.isExpanded && tab == .system)
        if tab == .home {
            calendar.refreshIfStale()
            hardware.refreshBluetoothIfAuthorized()
        } else if tab == .files {
            filesTray.ensureScreenshotWatcherActive()
        }
        applyPanelFrame(for: targetMode, tab: tab, subView: homeSubView) {
            isShowingInlineSettings = false
            activeTab = tab
            if !mode.isExpanded {
                mode = .expanded
            }
        }
    }

    func toggleInlineSettings() {
        if isEditingText {
            endTextInput()
        }
        let targetMode: NotchMode = mode.isExpanded ? mode : .expanded
        let showSettings = !mode.isExpanded ? true : !isShowingInlineSettings
        let effectiveSubView: HomeSubView = showSettings ? .overview : homeSubView
        system.setSystemTabVisible(!showSettings && activeTab == .system)
        applyPanelFrame(for: targetMode, tab: activeTab, subView: effectiveSubView) {
            isShowingInlineSettings = showSettings
            if !mode.isExpanded {
                mode = .expanded
            }
        }
    }

    private func applyPanelFrame(
        for targetMode: NotchMode,
        tab: NotchTab,
        subView: HomeSubView,
        stateMutation: () -> Void
    ) {
        panelShrinkTask?.cancel()

        let latestGeometry = NotchGeometry(screen: NotchGeometry.preferredScreen(for: displayPreference))
        if latestGeometry != geometry {
            geometry = latestGeometry
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let targetFrame = geometry.panelFrame(
            for: targetMode,
            homeSubView: subView,
            activeTab: tab,
            idleAppearance: idleAppearance,
            idleWidth: idleWidth
        )
        let currentFrame = panel?.frame ?? targetFrame
        let isGrowing = targetFrame.width > currentFrame.width || targetFrame.height > currentFrame.height
        let isOffCenter = abs(currentFrame.midX - geometry.screenFrame.midX) > 1
            || abs(currentFrame.maxY - geometry.screenFrame.maxY) > 1

        if isGrowing || isOffCenter {
            // Grow (or re-center) atomically before animating so SwiftUI never clips or drifts off center.
            let immediateSize = isGrowing
                ? CGSize(
                    width: max(currentFrame.width, targetFrame.width),
                    height: max(currentFrame.height, targetFrame.height)
                )
                : targetFrame.size
            resizePanelAtomically(to: geometry.centeredFrame(size: immediateSize))
        }

        // Mutate state outside withAnimation so outgoing mode views tear down immediately while only the shell animates.
        stateMutation()
        syncPanelFocusAbility()
        updateTrackingRect?()

        if (panel?.frame ?? targetFrame) != targetFrame {
            // Wait until the closing spring finishes before shrinking the NSWindow to its final bounds.
            let shrinkDelayNs: UInt64 = reduceMotion ? 180_000_000 : 360_000_000
            panelShrinkTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: shrinkDelayNs)
                guard !Task.isCancelled, let self else { return }
                let finalSubView: HomeSubView = (self.mode.isExpanded && self.isShowingInlineSettings) ? .overview : self.homeSubView
                let finalFrame = self.geometry.panelFrame(
                    for: self.mode,
                    homeSubView: finalSubView,
                    activeTab: self.activeTab,
                    idleAppearance: self.idleAppearance,
                    idleWidth: self.idleWidth
                )
                self.resizePanelAtomically(to: finalFrame)
                self.updateTrackingRect?()
            }
        }
    }

    private func resizePanelAtomically(to frame: CGRect) {
        guard let panel else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(frame, display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        CATransaction.commit()
    }

    func toggleExpanded() {
        if mode.isExpanded {
            collapse()
        } else {
            setMode(.expanded)
        }
    }

    func collapse() {
        if isEditingText {
            endTextInput()
        }
        syncCollapsedMode()
        setMode(lastNonExpandedMode)
    }

    func showCompact(_ activity: CompactActivity) {
        activeCompactActivities = [activity]
        compactOverflowOffset = 0
        setMode(.compact(activity))
    }

    func cycleCompactOverflow() {
        let count = activeCompactActivities.count
        guard count >= 3 else { return }
        compactOverflowOffset = (compactOverflowOffset + 1) % (count - 1)
    }

    // MARK: - Live Activity Priority & Alerts

    func syncCollapsedMode() {
        let isMemoryAlert = ramAlertEnabled && system.snapshot.usedPercent >= SystemLogic.ramAlertThresholdPercent
        let activeList = CompactActivity.activeActivities(
            hasMeetingHeadsUp: meetingHeadsUp != nil,
            pomodoroRunning: productivity.pomodoro.isRunning,
            pomodoroPaused: productivity.pomodoro.isPaused,
            showPausedPomodoroInNotch: showPausedPomodoroInNotch,
            hasActiveAIWork: ai.workingAgent != nil,
            isMemoryAlertActive: isMemoryAlert,
            isNetworkDisconnected: system.network.status.isDisconnected,
            isMusicPlaying: music.track?.isPlaying == true,
            isCaffeineActive: caffeine.isActive
        )
        if activeCompactActivities != activeList {
            activeCompactActivities = activeList
            compactOverflowOffset = 0
        }
        let desired: NotchMode
        if let activeAlert {
            desired = .alert(activeAlert)
        } else if let primary = activeList.first {
            desired = .compact(primary)
        } else {
            desired = .idle
        }
        lastNonExpandedMode = desired
        if !mode.isExpanded && mode != desired {
            setMode(desired)
        }
    }

    func handleIncomingURL(_ url: URL) {
        if let event = AIActivityLogic.parseIncomingURL(url, expectedToken: hookToken) {
            ai.handleEvent(event)
            return
        }
        if let terminalEvent = TerminalSessionLogic.parseTerminalURL(url, expectedToken: hookToken) {
            triggerTerminalCommandAlert(terminalEvent)
        }
    }

    func openAgentFromAlert(_ agent: AIAgentKind) {
        ai.openAgentApp(agent)
        dismissActiveAlert()
    }

    func openTerminalFromAlert(_ appName: String?) {
        terminal.activateTerminalApp(named: appName)
        dismissActiveAlert()
    }

    func openCompactActivity(_ activity: CompactActivity) {
        hoverTask?.cancel()
        if activity == .ai,
           let session = ai.primarySession,
           session.state == .permission {
            ai.openAgentApp(session.agent)
        } else {
            selectTab(activity.targetTab)
        }
    }

    func triggerAIFinishedAlert(agent: AIAgentKind) {
        guard !isQuietModeActive else { return }
        if alertSoundsEnabled {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
        idleHappyUntil = Date().addingTimeInterval(6)
        activeAlert = .aiFinished(agent: agent)
        scheduleAlertAutoDismiss(after: 4.0)
        if mode.isExpanded {
            showToast("\(agent.displayName) finished")
        }
        syncCollapsedMode()
    }

    func triggerTerminalCommandAlert(_ event: TerminalCommandEvent) {
        guard !isQuietModeActive else { return }
        if alertSoundsEnabled {
            NSSound(named: NSSound.Name(event.succeeded ? "Glass" : "Basso"))?.play()
        }
        activeAlert = .terminalCommandFinished(
            command: event.command,
            exitCode: event.exitCode,
            durationSeconds: event.durationSeconds,
            appName: event.appName
        )
        scheduleAlertAutoDismiss(after: 5.0)
        if mode.isExpanded {
            showToast(event.succeeded ? "\(event.command) finished" : "\(event.command) failed")
        }
        syncCollapsedMode()
    }

    func triggerNetworkAlert(_ kind: NetworkAlertKind) {
        guard !isQuietModeActive else { return }
        if case .cameraMirror = activeAlert { return }
        if case .updating = activeAlert { return }

        activeAlert = .networkStatus(kind)
        scheduleAlertAutoDismiss(after: 3.0)
        if mode.isExpanded {
            switch kind {
            case .offline:
                showToast("Network Offline")
            case .noInternet:
                showToast("No Internet")
            case .backOnline(_, let latencyMs):
                showToast("Back Online · \(latencyMs) ms")
            }
        }
        syncCollapsedMode()
    }

    func triggerHeadphonesConnectedAlert(_ status: HeadphoneStatus) {
        guard headphonesCardEnabled, !isQuietModeActive else { return }
        activeAlert = .headphonesConnected(
            name: status.name,
            batteryPercent: status.batteryPercent,
            isAirPods: status.isAirPods
        )
        scheduleAlertAutoDismiss(after: 4.0)
        if mode.isExpanded {
            showToast("\(status.name) connected")
        }
        syncCollapsedMode()
    }

    func triggerChargingConnectedAlert(_ status: BatteryStatus) {
        guard chargingCardEnabled, !isQuietModeActive else { return }
        activeAlert = .chargingConnected(
            batteryPercent: status.percentage,
            etaText: status.formattedETA
        )
        scheduleAlertAutoDismiss(after: 4.0)
        if mode.isExpanded {
            showToast("Charging · \(status.percentage)%")
        }
        syncCollapsedMode()
    }

    func triggerLowBatteryAlert(percentage: Int, isCritical: Bool) {
        guard lowBatteryAlertsEnabled, (!isQuietModeActive || isCritical) else { return }
        if alertSoundsEnabled {
            NSSound(named: NSSound.Name("Funk"))?.play()
        }
        activeAlert = .lowBattery(percentage: percentage, isCritical: isCritical)
        scheduleAlertAutoDismiss(after: isCritical ? 8.0 : 6.0)
        if mode.isExpanded {
            showToast(isCritical ? "Battery critical · \(percentage)%" : "Low battery · \(percentage)%")
        }
        syncCollapsedMode()
    }

    func triggerHeadphoneLowBatteryAlert(_ status: HeadphoneStatus, isCritical: Bool) {
        guard lowBatteryAlertsEnabled, (!isQuietModeActive || isCritical), let pct = status.batteryPercent else { return }
        if alertSoundsEnabled {
            NSSound(named: NSSound.Name("Funk"))?.play()
        }
        activeAlert = .headphoneLowBattery(
            name: status.name,
            batteryPercent: pct,
            isAirPods: status.isAirPods,
            isCritical: isCritical
        )
        scheduleAlertAutoDismiss(after: isCritical ? 7.0 : 5.5)
        if mode.isExpanded {
            showToast("\(status.name) · \(pct)%")
        }
        syncCollapsedMode()
    }

    func triggerPomodoroCompletedAlert() {
        if alertSoundsEnabled {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
        idleHappyUntil = Date().addingTimeInterval(6)
        activeAlert = .pomodoroComplete(durationMinutes: productivity.pomodoro.durationMinutes)
        scheduleAlertAutoDismiss(after: 9)
        if mode.isExpanded {
            showToast("Focus session complete")
        }
        syncCollapsedMode()
    }

    func openCameraMirror() {
        alertAutoDismissTask?.cancel()
        hoverTask?.cancel()
        activeAlert = .cameraMirror
        setMode(.alert(.cameraMirror))
        cameraMirror.start()
    }

    func toggleCameraMirror() {
        if case .alert(.cameraMirror) = mode {
            dismissActiveAlert()
        } else {
            openCameraMirror()
        }
    }

    func activateCaffeine(_ duration: CaffeineDuration) {
        if caffeine.activate(duration: duration) {
            if mode.isExpanded {
                showToast("Keep Awake ON · \(duration.shortLabel)")
            }
        } else if mode.isExpanded {
            showToast("Could not enable Keep Awake")
        }
    }

    func deactivateCaffeine() {
        caffeine.deactivate()
        if mode.isExpanded {
            showToast("Keep Awake OFF")
        }
    }

    func showBluetoothQuickMenu() {
        hardware.refreshBluetoothDevices()

        var entries: [NotchMenuEntry] = [
            .header(
                title: HardwareStatusLogic.formatMacBatteryMenuLine(hardware.battery),
                symbolName: hardware.battery?.isCharging == true ? "battery.100percent.bolt" : "battery.75percent"
            ),
            .separator
        ]

        if !hardware.isBluetoothPoweredOn {
            entries.append(.header(title: "Bluetooth is Off", symbolName: HardwareStatusLogic.bluetoothSymbolToken))
        } else if hardware.bluetoothDevices.isEmpty {
            entries.append(.header(title: "No paired Bluetooth devices"))
        } else {
            let isBusy = hardware.busyBluetoothAddress != nil
            for device in hardware.bluetoothDevices {
                let isTargetBusy = hardware.busyBluetoothAddress == device.address
                let rowTitle = isTargetBusy
                    ? "\(device.name) (Working…)"
                    : HardwareStatusLogic.formatBluetoothMenuRow(device)
                entries.append(
                    .action(
                        title: rowTitle,
                        symbolName: device.kind.systemImage,
                        isChecked: device.isConnected,
                        isEnabled: !isBusy
                    ) { [weak self] in
                        self?.toggleBluetoothDevice(device)
                    }
                )
            }
        }

        entries.append(.separator)
        entries.append(
            .action(title: "Refresh Devices", symbolName: "arrow.clockwise") { [weak self] in
                self?.hardware.refreshBluetoothDevices()
                self?.showToast("Bluetooth refreshed")
            }
        )
        entries.append(
            .action(title: "Open Bluetooth Settings…", symbolName: "gearshape") { [weak self] in
                self?.hardware.openBluetoothSettings()
            }
        )

        NotchPopupMenu.showMenu(entries: entries)
    }

    func toggleBluetoothDevice(_ device: BluetoothDeviceStatus) {
        if mode.isExpanded {
            showToast(device.isConnected ? "Disconnecting \(device.name)…" : "Connecting \(device.name)…")
        }
        hardware.toggleBluetoothConnection(address: device.address) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .connected(let name):
                if self.mode.isExpanded {
                    self.showToast("Connected \(name)")
                }
            case .disconnected(let name):
                if self.mode.isExpanded {
                    self.showToast("Disconnected \(name)")
                }
            case .bluetoothOff:
                self.showToast("Bluetooth is off")
            case .deviceNotFound:
                self.showToast("\(device.name) not found")
            case .failed(let name):
                self.showToast("Could not reach \(name)")
            }
        }
    }

    func dismissActiveAlert() {
        alertAutoDismissTask?.cancel()
        if case .cameraMirror = activeAlert {
            cameraMirror.stop()
        }
        activeAlert = nil
        syncCollapsedMode()
    }

    func restartPomodoroFromAlert() {
        alertAutoDismissTask?.cancel()
        activeAlert = nil
        productivity.resetPomodoro()
        productivity.togglePomodoro()
        syncCollapsedMode()
    }

    func joinMeetingFromAlert(_ url: URL) {
        cameraMirror.stop()
        calendar.openMeeting(url)
        dismissActiveAlert()
    }

    private func evaluateMeetingAlerts() {
        let activeIDs = Set(calendar.upcomingEvents.map(\.id))
        triggeredStartingMeetingIDs.formIntersection(activeIDs)

        let currentNow = calendar.now
        var nextHeadsUp: MeetingHeadsUp?

        for event in calendar.upcomingEvents {
            guard !event.isAllDay,
                  let stage = CalendarLogic.meetingAlertStage(
                      now: currentNow,
                      startDate: event.startDate,
                      endDate: event.endDate
                  ) else {
                continue
            }

            switch stage {
            case .startingNow:
                if !triggeredStartingMeetingIDs.contains(event.id) {
                    triggeredStartingMeetingIDs.insert(event.id)
                    presentMeetingStartingAlert(event: event)
                }
            case .headsUp(let minutesRemaining):
                if case .meetingStarting(let activeEventId, _, _, _) = activeAlert, activeEventId == event.id {
                    continue
                }
                if nextHeadsUp == nil {
                    nextHeadsUp = MeetingHeadsUp(event: event, minutesRemaining: minutesRemaining)
                }
            }
        }

        if meetingHeadsUp != nextHeadsUp {
            meetingHeadsUp = nextHeadsUp
            syncCollapsedMode()
        }
    }

    private func presentMeetingStartingAlert(event: CalendarEventItem) {
        if alertSoundsEnabled {
            NSSound(named: NSSound.Name("Ping"))?.play()
        }
        activeAlert = .meetingStarting(
            eventId: event.id,
            title: event.title,
            provider: event.meetingProvider,
            url: event.meetingURL
        )
        scheduleAlertAutoDismiss(after: 45)
        if mode.isExpanded {
            showToast("Starting now: \(event.title)")
        }
        syncCollapsedMode()
    }

    private func scheduleAlertAutoDismiss(after seconds: TimeInterval) {
        alertAutoDismissTask?.cancel()
        alertAutoDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismissActiveAlert()
        }
    }

    func beginTextInput() {
        isEditingText = true
        hoverTask?.cancel()
        panel?.allowsKeyFocus = true
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    func endTextInput() {
        isEditingText = false
        panel?.allowsKeyFocus = false
        if panel?.isKeyWindow == true {
            panel?.resignKey()
        }
    }

    func handleDragEntered() {
        isDragTargeted = true
        hoverTask?.cancel()
        if !mode.isExpanded || activeTab != .files {
            selectTab(.files)
        }
    }

    func handleDragExited() {
        isDragTargeted = false
    }

    private func isPointerInCompactControlZone() -> Bool {
        guard case .compact(let activity) = mode, let panel else { return false }
        let point = NSEvent.mouseLocation
        guard panel.frame.contains(point) else { return false }

        if activeCompactActivities.count >= 2,
           activeCompactActivities.contains(activity),
           let layout = CompactActivity.dualSlotLayout(
               active: activeCompactActivities,
               overflowOffset: compactOverflowOffset
           ) {
            let rightNeedsClick = !layout.hidden.isEmpty
                || (layout.right == .ai && ai.workingState == .permission)
            if rightNeedsClick && NotchGeometry.isPointInRightCompactZone(
                point: point,
                panelFrame: panel.frame,
                centerGapWidth: geometry.notchCenterGapWidth
            ) {
                return true
            }
            let leftNeedsClick = layout.left == .music
                || (layout.left == .ai && ai.workingState == .permission)
            if leftNeedsClick && NotchGeometry.isPointInLeftCompactZone(
                point: point,
                panelFrame: panel.frame,
                centerGapWidth: geometry.notchCenterGapWidth
            ) {
                return true
            }
            return false
        }

        if activity == .ai && ai.workingState == .permission {
            return true
        }
        if activity == .music || activity == .caffeine {
            return NotchGeometry.isPointInRightCompactZone(
                point: point,
                panelFrame: panel.frame,
                centerGapWidth: geometry.notchCenterGapWidth
            )
        }
        return false
    }

    func setHoveringCompactControls(_ hovering: Bool) {
        isHoveringCompactControls = hovering
        if hovering {
            hoverTask?.cancel()
        } else if case .compact = mode,
                  hoverToExpandEnabled,
                  let panel,
                  panel.frame.contains(NSEvent.mouseLocation),
                  !isPointerInCompactControlZone() {
            handleHoverChanged(true)
        }
    }

    func setPresentingFilePicker(_ presenting: Bool) {
        isPresentingFilePicker = presenting
        if presenting {
            hoverTask?.cancel()
        }
    }

    func handleHoverChanged(_ hovering: Bool) {
        guard hoverToExpandEnabled else { return }
        hoverTask?.cancel()

        if hovering {
            guard !mode.isExpanded && !mode.isAlert && !isHoveringCompactControls else { return }
            let delayMs = mode.isCompact ? 160 : 120
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled,
                      let self,
                      !self.isHoveringCompactControls,
                      !self.isPointerInCompactControlZone() else { return }
                self.setMode(.expanded)
            }
        } else {
            guard mode.isExpanded, !isEditingText, !isDragTargeted, !isTrackingMenu, !isPresentingFilePicker else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(240))
                guard !Task.isCancelled,
                      let self,
                      !self.isEditingText,
                      !self.isDragTargeted,
                      !self.isTrackingMenu,
                      !self.isPresentingFilePicker else { return }
                if let panel = self.panel, panel.frame.contains(NSEvent.mouseLocation) {
                    return
                }
                self.collapse()
            }
        }
    }

    // MARK: - Phase 2 Files Tray Staging

    func stageDroppedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        filesTray.stageFiles(urls)
        selectTab(.files)
        showToast(urls.count == 1 ? "Staged \(urls[0].lastPathComponent)" : "Staged \(urls.count) files")
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) {
                self?.toastMessage = nil
            }
        }
    }

    // MARK: - Window Management

    private func setupPanel() {
        guard panel == nil else { return }
        refreshGeometry()

        let initialFrame = geometry.panelFrame(
            for: mode,
            homeSubView: homeSubView,
            activeTab: activeTab,
            idleAppearance: idleAppearance,
            idleWidth: idleWidth
        )
        let notchPanel = NotchPanel(contentRect: initialFrame)
        notchPanel.onCancel = { [weak self] in
            self?.collapse()
        }

        let container = NotchPassthroughContainerView(
            rootView: NotchRootView(manager: self),
            frame: CGRect(origin: .zero, size: initialFrame.size),
            activeHitRectProvider: { [weak self] size in
                guard let self else { return .zero }
                return self.geometry.hitRectInPanel(
                    for: self.mode,
                    homeSubView: self.homeSubView,
                    activeTab: self.activeTab,
                    idleAppearance: self.idleAppearance,
                    idleWidth: self.idleWidth,
                    in: size
                )
            }
        )
        container.onHoverChanged = { [weak self] hovering in
            self?.handleHoverChanged(hovering)
        }
        container.onDragEntered = { [weak self] in
            self?.handleDragEntered()
        }
        container.onDragExited = { [weak self] in
            self?.handleDragExited()
        }
        container.onFilesDropped = { [weak self] urls in
            self?.stageDroppedFiles(urls)
        }
        self.updateTrackingRect = { [weak container] in
            container?.updateTrackingRect()
        }

        notchPanel.contentView = container
        notchPanel.orderFrontRegardless()
        self.panel = notchPanel
        syncPanelFocusAbility()
    }

    private func syncPanelFocusAbility() {
        panel?.allowsKeyFocus = isEditingText
        if !mode.isExpanded, panel?.isKeyWindow == true {
            panel?.resignKey()
        }
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.relocateToPreferredScreen()
                self.syncCursorScreenMonitor()
            }
        }
    }

    // MARK: - Launch at Login (SMAppService)

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLoginEnabled = (status == .enabled)
        launchAtLoginNeedsApproval = (status == .requiresApproval)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = error.localizedDescription
        }
        refreshLaunchAtLoginStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func relocateToPreferredScreen() {
        refreshGeometry()
        let effectiveSubView: HomeSubView = (mode.isExpanded && isShowingInlineSettings) ? .overview : homeSubView
        let updated = geometry.panelFrame(
            for: mode,
            homeSubView: effectiveSubView,
            activeTab: activeTab,
            idleAppearance: idleAppearance,
            idleWidth: idleWidth
        )
        resizePanelAtomically(to: updated)
        updateTrackingRect?()
    }

    private func syncCursorScreenMonitor() {
        if let cursorScreenMonitor {
            NSEvent.removeMonitor(cursorScreenMonitor)
            self.cursorScreenMonitor = nil
        }
        guard displayPreference == .followCursor, NSScreen.screens.count > 1 else { return }
        cursorScreenMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = CACurrentMediaTime()
                guard now - self.lastCursorScreenCheck >= 0.35 else { return }
                self.lastCursorScreenCheck = now
                guard !self.mode.isExpanded, !self.mode.isAlert else { return }
                let candidate = NotchGeometry(screen: NotchGeometry.preferredScreen(for: .followCursor))
                if candidate.screenFrame != self.geometry.screenFrame {
                    self.relocateToPreferredScreen()
                }
            }
        }
    }

    private func observeMenuTracking() {
        menuBeginObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isTrackingMenu = true
                self?.hoverTask?.cancel()
            }
        }
        menuEndObserver = NotificationCenter.default.addObserver(
            forName: NSMenu.didEndTrackingNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isTrackingMenu = false
            }
        }
    }

    private func observeDisplaySleepAndLock() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let sleepNames: [Notification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification
        ]
        for name in sleepNames {
            workspaceSleepObservers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.isScreenSleeping = true
                        self?.syncDisplayAsleep()
                    }
                }
            )
        }

        let wakeNames: [Notification.Name] = [
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification
        ]
        for name in wakeNames {
            workspaceSleepObservers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.isScreenSleeping = false
                        self?.syncDisplayAsleep()
                    }
                }
            )
        }

        let distributedCenter = DistributedNotificationCenter.default()
        distributedLockObservers.append(
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLocked = true
                    self?.syncDisplayAsleep()
                }
            }
        )
        distributedLockObservers.append(
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isScreenLocked = false
                    self?.syncDisplayAsleep()
                }
            }
        )
    }

    private func syncDisplayAsleep() {
        let asleep = isScreenSleeping || isScreenLocked
        guard asleep != isDisplayAsleep else { return }
        isDisplayAsleep = asleep
        clipboard.setDisplayAsleep(asleep)
        system.setDisplayAsleep(asleep)
        calendar.setDisplayAsleep(asleep)
        filesTray.setDisplayAsleep(asleep)
        music.setDisplayAsleep(asleep)
        hardware.setDisplayAsleep(asleep)
        if !asleep {
            refreshFullscreenQuietState()
            checkForUpdatesIfDue()
        }
    }

    private func observeFullscreenAndScreenShare() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let workspaceEvents: [Notification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        for name in workspaceEvents {
            workspaceFullscreenObservers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.scheduleFullscreenQuietCheck()
                    }
                }
            )
        }

        screenParamObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleFullscreenQuietCheck()
            }
        }

        refreshFullscreenQuietState()
    }

    private func scheduleFullscreenQuietCheck() {
        fullscreenCheckTask?.cancel()
        fullscreenCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.refreshFullscreenQuietState()
        }
    }

    private func refreshFullscreenQuietState() {
        guard fullscreenQuietEnabled, !isDisplayAsleep else {
            if isFullscreenOrSharing {
                isFullscreenOrSharing = false
                syncCollapsedMode()
            }
            return
        }

        let sf = geometry.screenFrame
        let primaryMaxY = (NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.screens.first)?.frame.maxY ?? sf.maxY
        let cgScreenFrame = CGRect(x: sf.minX, y: primaryMaxY - sf.maxY, width: sf.width, height: sf.height)
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1

        var frontmostBounds: [CGRect] = []
        var hasMenuBar = false
        var owners: [String] = []

        if let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for info in infoList {
                let owner = info[kCGWindowOwnerName as String] as? String ?? ""
                if !owner.isEmpty {
                    owners.append(owner)
                }
                guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                    continue
                }
                let layer = info[kCGWindowLayer as String] as? Int ?? 0
                let pid = info[kCGWindowOwnerPID as String] as? Int32 ?? -1

                if owner == "Window Server", layer == 24, bounds.intersects(cgScreenFrame) {
                    hasMenuBar = true
                } else if layer == 0, pid == frontPID, pid != selfPID, bounds.intersects(cgScreenFrame) {
                    frontmostBounds.append(bounds)
                }
            }
        }

        let quiet = DisplayQuietLogic.isFullscreenOrScreenSharing(
            frontmostWindowBounds: frontmostBounds,
            hasMenuBarOnScreen: hasMenuBar,
            screenFrame: cgScreenFrame,
            notchHeight: geometry.notchSafeTopHeight,
            activeWindowOwners: owners
        )

        if quiet != isFullscreenOrSharing {
            isFullscreenOrSharing = quiet
            syncCollapsedMode()
        }
    }

    private func refreshGeometry() {
        geometry = NotchGeometry(screen: NotchGeometry.preferredScreen(for: displayPreference))
    }

    // MARK: - Global Shortcuts

    func setHotKeysSuspended(_ suspended: Bool) {
        guard areHotKeysSuspended != suspended else { return }
        areHotKeysSuspended = suspended
        if suspended {
            unregisterAllHotKeys()
        } else {
            reregisterAllHotKeys()
        }
    }

    @discardableResult
    func setShortcut(_ shortcut: GlobalShortcut?, for action: ShortcutAction) -> String? {
        if let shortcut {
            guard shortcut.isValid else {
                return "Include at least one modifier (⌘, ⌥, or ⌃) with a valid key."
            }
            if let conflict = ShortcutLogic.conflictAction(for: shortcut, excluding: action, in: shortcutBindings) {
                return "Already assigned to \(conflict.title)."
            }
            shortcutBindings[action] = shortcut
        } else {
            shortcutBindings.removeValue(forKey: action)
        }

        if let data = try? JSONEncoder().encode(shortcutBindings) {
            UserDefaults.standard.set(data, forKey: Self.shortcutBindingsKey)
        }
        if !areHotKeysSuspended {
            reregisterAllHotKeys()
        }
        return nil
    }

    func resetShortcutsToDefaults() {
        shortcutBindings = ShortcutLogic.defaultBindings
        UserDefaults.standard.removeObject(forKey: Self.shortcutBindingsKey)
        if !areHotKeysSuspended {
            reregisterAllHotKeys()
        }
    }

    private func registerGlobalHotKeys() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                let manager = Unmanaged<NotchManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.handleHotKeyTriggered(id: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        guard status == noErr else { return }
        reregisterAllHotKeys()
    }

    private func handleHotKeyTriggered(id: UInt32) {
        guard let action = ShortcutAction(hotKeyID: id) else { return }
        switch action {
        case .toggleNotch:
            toggleExpanded()
        case .openBoard:
            if mode.isExpanded && activeTab == .clipboard {
                collapse()
            } else {
                selectTab(.clipboard)
            }
        case .quickNote:
            if mode.isExpanded && activeTab == .notes {
                collapse()
            } else {
                selectTab(.notes)
            }
        case .toggleFocus:
            productivity.togglePomodoro()
            syncCollapsedMode()
            if mode.isExpanded {
                showToast(productivity.pomodoro.isRunning ? "Focus started" : "Focus paused")
            }
        case .cameraMirror:
            toggleCameraMirror()
        }
    }

    private func unregisterAllHotKeys() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func reregisterAllHotKeys() {
        unregisterAllHotKeys()
        let signature = OSType(0x464C_5159) // 'FLQY'
        for action in ShortcutAction.allCases {
            guard let binding = shortcutBindings[action], binding.isValid else { continue }
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: action.hotKeyID)
            let status = RegisterEventHotKey(
                binding.keyCode,
                binding.carbonModifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let hotKeyRef {
                hotKeyRefs[action] = hotKeyRef
            }
        }
    }

    // MARK: - Software Updates

    var availableUpdateVersion: String? {
        if case .updateAvailable(let release) = updateStatus {
            return release.version
        }
        return nil
    }

    func checkForUpdatesIfDue(now: Date = Date()) {
        guard !isDisplayAsleep, !updateStatus.isBusy, updateCheckTask == nil else { return }
        let lastChecked = UserDefaults.standard.object(forKey: Self.lastUpdateCheckKey) as? Date
        guard UpdateLogic.shouldAutoCheckForUpdates(lastCheckedAt: lastChecked, now: now) else { return }
        checkForUpdates(presentAlert: false, silent: true)
    }

    private func maybeNotifyAvailableUpdate() {
        guard !isQuietModeActive, case .updateAvailable(let release) = updateStatus else { return }
        let lastNotified = UserDefaults.standard.string(forKey: Self.lastNotifiedUpdateVersionKey)
        guard lastNotified != release.version else { return }
        UserDefaults.standard.set(release.version, forKey: Self.lastNotifiedUpdateVersionKey)
        showToast("Floqy v\(release.version) available in Settings")
    }

    func checkForUpdates(presentAlert: Bool = false, silent: Bool = false) {
        guard !updateStatus.isBusy else { return }
        if silent && updateCheckTask != nil { return }
        UserDefaults.standard.set(Date(), forKey: Self.lastUpdateCheckKey)
        if !silent {
            updateCheckTask?.cancel()
            updateStatus = .checking
        }

        let currentVersion = UpdateLogic.currentAppVersion()
        var request = URLRequest(
            url: UpdateLogic.latestReleaseAPIURL,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 10
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Floqy/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        updateCheckTask = Task { [weak self] in
            let nextStatus: UpdateCheckStatus
            do {
                let session = URLSession(configuration: .ephemeral)
                defer { session.finishTasksAndInvalidate() }
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    if http.statusCode == 403 || http.statusCode == 429 {
                        nextStatus = .failed("GitHub rate limit reached. Try again later.")
                    } else {
                        nextStatus = .failed("Update server returned HTTP \(http.statusCode).")
                    }
                } else if let release = UpdateLogic.parseLatestRelease(from: data) {
                    if UpdateLogic.isNewer(latest: release.version, than: currentVersion) {
                        nextStatus = .updateAvailable(release)
                    } else {
                        nextStatus = .upToDate(latestVersion: release.version)
                    }
                } else {
                    nextStatus = .failed("Could not read latest release metadata.")
                }
            } catch is CancellationError {
                return
            } catch {
                nextStatus = .failed("Could not reach GitHub: \(error.localizedDescription)")
            }

            guard let self else { return }
            self.updateCheckTask = nil
            if silent {
                if case .failed = nextStatus {
                    return
                }
                self.updateStatus = nextStatus
                if self.mode.isExpanded {
                    self.maybeNotifyAvailableUpdate()
                }
            } else {
                self.updateStatus = nextStatus
                if presentAlert {
                    self.presentUpdateAlert(for: nextStatus, currentVersion: currentVersion)
                }
            }
        }
    }

    var canSelfInstallUpdate: Bool {
        UpdateInstaller.canSelfInstallCurrentApp()
    }

    func installAvailableUpdate(presentErrorAlert: Bool = false) {
        guard case .updateAvailable(let release) = updateStatus else { return }
        guard canSelfInstallUpdate, release.dmgURL != nil, release.dmgSHA256 != nil else {
            openUpdateDownload()
            return
        }

        updateCheckTask?.cancel()
        alertAutoDismissTask?.cancel()
        hoverTask?.cancel()
        updateStatus = .installing(progress: 0, stage: "Downloading v\(release.version)…")
        activeAlert = .updating(version: release.version)
        setMode(.alert(.updating(version: release.version)))

        updateCheckTask = Task { [weak self] in
            let manager = self
            do {
                let stagedAppURL = try await UpdateInstaller.downloadAndStage(release: release) { [weak manager] fraction in
                    Task { @MainActor in
                        guard let self = manager, case .installing = self.updateStatus else { return }
                        if fraction >= 0.999 {
                            self.updateStatus = .installing(progress: 0.9, stage: "Verifying & unpacking…")
                        } else {
                            let pct = Int((fraction * 100).rounded())
                            self.updateStatus = .installing(
                                progress: fraction * 0.85,
                                stage: "Downloading v\(release.version)… \(pct)%"
                            )
                        }
                    }
                }

                guard let self else { return }
                self.updateStatus = .installing(progress: 1.0, stage: "Restarting Floqy…")
                try UpdateInstaller.replaceAndRelaunch(
                    stagedAppURL: stagedAppURL,
                    targetAppURL: Bundle.main.bundleURL
                )
                NSApp.terminate(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    exit(0)
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self else { return }
                self.updateCheckTask = nil
                if case .updating = self.activeAlert {
                    self.dismissActiveAlert()
                }
                let message = error.localizedDescription
                self.updateStatus = .failed(message)
                if presentErrorAlert {
                    self.presentUpdateAlert(for: .failed(message), currentVersion: UpdateLogic.currentAppVersion())
                }
            }
        }
    }

    func openUpdateDownload() {
        if case .updateAvailable(let release) = updateStatus {
            NSWorkspace.shared.open(release.dmgURL ?? release.releaseURL)
            return
        }
        NSWorkspace.shared.open(UpdateLogic.releasesPageURL)
    }

    private func presentUpdateAlert(for status: UpdateCheckStatus, currentVersion: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()

        switch status {
        case .updateAvailable(let release):
            alert.alertStyle = .informational
            alert.messageText = "Floqy v\(release.version) is available"
            if canSelfInstallUpdate, release.dmgURL != nil, release.dmgSHA256 != nil {
                alert.informativeText = "You are currently on v\(currentVersion). Floqy can download, verify, and restart into the new version automatically."
                alert.addButton(withTitle: "Install & Relaunch")
                alert.addButton(withTitle: "Download DMG")
                alert.addButton(withTitle: "Later")
                let response = alert.runModal()
                if response == .alertFirstButtonReturn {
                    installAvailableUpdate(presentErrorAlert: true)
                } else if response == .alertSecondButtonReturn {
                    openUpdateDownload()
                }
            } else {
                alert.informativeText = "You are currently on v\(currentVersion). Download the latest DMG from GitHub?"
                alert.addButton(withTitle: "Download DMG")
                alert.addButton(withTitle: "Later")
                if alert.runModal() == .alertFirstButtonReturn {
                    openUpdateDownload()
                }
            }

        case .upToDate(let version):
            alert.alertStyle = .informational
            alert.messageText = "Floqy is up to date"
            alert.informativeText = "You are running the latest version (v\(version))."
            alert.addButton(withTitle: "OK")
            alert.runModal()

        case .failed(let message):
            alert.alertStyle = .warning
            alert.messageText = "Could not check for updates"
            alert.informativeText = message
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Open Releases")
            if alert.runModal() == .alertSecondButtonReturn {
                NSWorkspace.shared.open(UpdateLogic.releasesPageURL)
            }

        case .idle, .checking, .installing:
            break
        }
    }
}
