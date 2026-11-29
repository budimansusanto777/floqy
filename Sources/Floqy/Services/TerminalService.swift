// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Combine
import Foundation

/// Lists open macOS Terminal.app windows/tabs, renames custom titles, and focuses or opens Terminal windows on demand.
@MainActor
final class TerminalService: ObservableObject {
    @Published private(set) var sessions: [TerminalSessionItem] = []
    @Published private(set) var isRefreshing: Bool = false
    @Published private(set) var permissionDenied: Bool = false
    @Published private(set) var isZshHookInstalled: Bool = false

    private static let terminalBundleID = "com.apple.Terminal"
    private nonisolated static let appleScriptQueue = DispatchQueue(label: "com.floqy.terminal.applescript", qos: .userInitiated)
    private let hookToken: String
    private static var zshrcURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".zshrc")
    }

    init(hookToken: String = HookTokenStore.loadOrCreateToken()) {
        self.hookToken = hookToken
        refreshZshHookStatus()
    }

    func refreshZshHookStatus() {
        guard let content = try? String(contentsOf: Self.zshrcURL, encoding: .utf8) else {
            isZshHookInstalled = false
            return
        }
        let installed = TerminalSessionLogic.isZshHookInstalled(in: content)
        let expectedSnippet = TerminalSessionLogic.zshHookSnippet(token: hookToken)
        if installed && !content.contains(expectedSnippet) {
            let upgraded = TerminalSessionLogic.installZshHook(in: content, token: hookToken)
            try? upgraded.write(to: Self.zshrcURL, atomically: true, encoding: .utf8)
        }
        isZshHookInstalled = installed
    }

    @discardableResult
    func toggleZshHook() -> String {
        refreshZshHookStatus()
        let url = Self.zshrcURL
        let existing = try? String(contentsOf: url, encoding: .utf8)
        let shouldRemove = TerminalSessionLogic.isZshHookInstalled(in: existing)
        let updated = shouldRemove
            ? TerminalSessionLogic.removeZshHook(from: existing)
            : TerminalSessionLogic.installZshHook(in: existing, token: hookToken)

        do {
            try updated.write(to: url, atomically: true, encoding: .utf8)
            refreshZshHookStatus()
            return shouldRemove
                ? "Terminal command alert hook removed from ~/.zshrc"
                : "Installed in ~/.zshrc (run: source ~/.zshrc or open a new terminal)"
        } catch {
            return "Could not update ~/.zshrc: \(error.localizedDescription)"
        }
    }

    func activateTerminalApp(named rawName: String?) {
        let normalized = rawName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let bundleID: String = switch normalized {
        case "iterm.app", "iterm2":
            "com.googlecode.iterm2"
        case "ghostty":
            "com.mitchellh.ghostty"
        case "warpterminal", "warp":
            "dev.warp.Warp-Stable"
        case "vscode":
            "com.microsoft.VSCode"
        case "cursor":
            "com.todesktop.230313mzl4w4u92"
        default:
            Self.terminalBundleID
        }

        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            running.activate(options: [.activateAllWindows])
            return
        }
        if let fallback = NSRunningApplication.runningApplications(withBundleIdentifier: Self.terminalBundleID).first {
            fallback.activate(options: [.activateAllWindows])
            return
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.terminalBundleID) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func refresh() {
        guard !isRefreshing else { return }

        // Avoid launching Terminal.app if it is not currently open.
        if NSRunningApplication.runningApplications(withBundleIdentifier: Self.terminalBundleID).isEmpty {
            sessions = []
            permissionDenied = false
            return
        }

        isRefreshing = true
        Task { [weak self] in
            let result = await Self.runAppleScript(Self.snapshotScript)

            guard let self else { return }
            self.isRefreshing = false
            if result.permissionDenied {
                self.permissionDenied = true
                self.sessions = []
            } else {
                self.permissionDenied = false
                self.sessions = TerminalSessionLogic.parseTerminalSnapshot(result.output ?? "")
            }
        }
    }

    func focus(_ session: TerminalSessionItem) {
        let tty = TerminalSessionLogic.escapeAppleScriptString(session.tty)
        let script = """
        tell application "Terminal"
            set matchedWindow to missing value
            set matchedTab to missing value
            if "\(tty)" is not "" then
                repeat with w in windows
                    try
                        repeat with t in tabs of w
                            if tty of t is "\(tty)" then
                                set matchedWindow to w
                                set matchedTab to t
                                exit repeat
                            end if
                        end repeat
                    end try
                    if matchedTab is not missing value then exit repeat
                end repeat
            end if
            if matchedTab is missing value then
                try
                    set matchedWindow to window id \(session.windowID)
                    set matchedTab to tab \(session.tabIndex) of matchedWindow
                end try
            end if
            if matchedWindow is not missing value and matchedTab is not missing value then
                set selected of matchedTab to true
                set index of matchedWindow to 1
            end if
            activate
        end tell
        """

        Task { [weak self] in
            let result = await Self.runAppleScript(script)
            guard let self, result.permissionDenied else { return }
            self.permissionDenied = true
        }
    }

    func rename(_ session: TerminalSessionItem, to newName: String) async -> Bool {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let tty = TerminalSessionLogic.escapeAppleScriptString(session.tty)
        let escapedName = TerminalSessionLogic.escapeAppleScriptString(trimmed)
        let script = """
        tell application "Terminal"
            set matchedTab to missing value
            if "\(tty)" is not "" then
                repeat with w in windows
                    try
                        repeat with t in tabs of w
                            if tty of t is "\(tty)" then
                                set matchedTab to t
                                exit repeat
                            end if
                        end repeat
                    end try
                    if matchedTab is not missing value then exit repeat
                end repeat
            end if
            if matchedTab is missing value then
                try
                    set matchedTab to tab \(session.tabIndex) of window id \(session.windowID)
                end try
            end if
            if matchedTab is not missing value then
                set custom title of matchedTab to "\(escapedName)"
                set title displays custom title of matchedTab to true
                return "1"
            end if
        end tell
        return "0"
        """

        let result = await Self.runAppleScript(script)

        if result.permissionDenied {
            permissionDenied = true
            return false
        }

        let didRename = result.output == "1"
        if didRename {
            refresh()
        }
        return didRename
    }

    func createNewWindow() {
        let script = """
        tell application "Terminal"
            do script ""
            activate
        end tell
        """

        Task { [weak self] in
            let result = await Self.runAppleScript(script)
            guard let self else { return }
            if result.permissionDenied {
                self.permissionDenied = true
                return
            }
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self.refresh()
        }
    }

    func openAutomationPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - AppleScript

    private nonisolated static let snapshotScript = """
    set outText to ""
    set fieldSep to ASCII character 31
    set rowSep to ASCII character 30
    tell application "Terminal"
        repeat with w in windows
            try
                set wid to id of w
                set wname to name of w
                set tabCount to count of tabs of w
                repeat with i from 1 to tabCount
                    set t to tab i of w
                    set ttyPath to ""
                    try
                        set ttyPath to tty of t
                    end try
                    set customTitleText to ""
                    try
                        if title displays custom title of t then
                            set customTitleText to custom title of t
                        end if
                    end try
                    set isBusyVal to "0"
                    try
                        if busy of t then set isBusyVal to "1"
                    end try
                    set procCSV to ""
                    set oldDelims to AppleScript's text item delimiters
                    try
                        set AppleScript's text item delimiters to ","
                        set procCSV to (processes of t) as string
                    end try
                    set AppleScript's text item delimiters to oldDelims
                    set rowText to (wid as string) & fieldSep & (i as string) & fieldSep & ttyPath & fieldSep & customTitleText & fieldSep & wname & fieldSep & isBusyVal & fieldSep & procCSV
                    if outText is "" then
                        set outText to rowText
                    else
                        set outText to outText & rowSep & rowText
                    end if
                end repeat
            end try
        end repeat
    end tell
    return outText
    """

    private nonisolated static func runAppleScript(_ source: String) async -> (output: String?, permissionDenied: Bool) {
        await withCheckedContinuation { continuation in
            appleScriptQueue.async {
                guard let script = NSAppleScript(source: source) else {
                    continuation.resume(returning: (nil, false))
                    return
                }
                var error: NSDictionary?
                let descriptor = script.executeAndReturnError(&error)
                if let error {
                    let errorCode = (error[NSAppleScript.errorNumber] as? Int) ?? 0
                    continuation.resume(returning: (nil, errorCode == -1743))
                    return
                }
                continuation.resume(returning: (descriptor.stringValue ?? "", false))
            }
        }
    }
}
