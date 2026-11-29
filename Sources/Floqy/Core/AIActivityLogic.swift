// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum AIAgentKind: String, CaseIterable, Identifiable, Codable, Hashable {
    case antigravity
    case geminiCLI
    case claudeCode
    case claudeDesktop

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .geminiCLI: return "Gemini CLI"
        case .claudeCode: return "Claude Code"
        case .claudeDesktop: return "Claude Desktop"
        }
    }

    var shortName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .geminiCLI: return "Gemini"
        case .claudeCode: return "Claude"
        case .claudeDesktop: return "Claude"
        }
    }

    var subtitle: String {
        switch self {
        case .antigravity: return "~/.gemini/config/hooks.json"
        case .geminiCLI: return "~/.gemini/settings.json"
        case .claudeCode: return "~/.claude/settings.json"
        case .claudeDesktop: return "Quick launch"
        }
    }

    var supportsHook: Bool {
        self != .claudeDesktop
    }
}

enum AIAgentEventState: String, Equatable {
    case working
    case permission
    case done
}

struct AIAgentEvent: Equatable {
    let agent: AIAgentKind
    let state: AIAgentEventState
}

struct ActiveAISession: Equatable, Identifiable {
    let agent: AIAgentKind
    let state: AIAgentEventState
    let startedAt: Date

    var id: AIAgentKind { agent }
}

struct AICompletionRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let agent: AIAgentKind
    let completedAt: Date

    init(id: UUID = UUID(), agent: AIAgentKind, completedAt: Date = Date()) {
        self.id = id
        self.agent = agent
        self.completedAt = completedAt
    }
}

struct LocalTokenUsageSummary: Equatable {
    let inputTokens: Int
    let outputTokens: Int
    let cacheReadTokens: Int
    let cacheWriteTokens: Int
    let estimatedCostUSD: Double

    static let empty = LocalTokenUsageSummary(
        inputTokens: 0,
        outputTokens: 0,
        cacheReadTokens: 0,
        cacheWriteTokens: 0,
        estimatedCostUSD: 0
    )

    var totalTokens: Int {
        inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens
    }

    static func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.0fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    static func formatUSD(_ amount: Double) -> String {
        String(format: "$%.2f", amount)
    }
}

/// Stores and verifies the shared per-user local token for authenticating `floqy://` hook invocations.
enum HookTokenStore {
    static var tokenFileURL: URL {
        FileManager.floqySupportDirectory.appendingPathComponent("hook.token")
    }

    static func loadOrCreateToken(fileURL: URL = tokenFileURL) -> String {
        if let existing = try? String(contentsOf: fileURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           isValidTokenFormat(existing) {
            return existing
        }

        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if (try? token.write(to: fileURL, atomically: true, encoding: .utf8)) != nil {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        }
        return token
    }

    static func matches(candidate: String?, expected: String) -> Bool {
        guard let candidate, !expected.isEmpty else { return false }
        let lhs = Array(candidate.utf8)
        let rhs = Array(expected.utf8)
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for i in lhs.indices {
            diff |= lhs[i] ^ rhs[i]
        }
        return diff == 0
    }

    private static func isValidTokenFormat(_ value: String) -> Bool {
        value.count >= 32 && value.unicodeScalars.allSatisfy {
            ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 102)
        }
    }
}

/// Pure helpers for `floqy://` hook URL parsing, non-destructive JSON hook merging, and local JSONL usage stats.
enum AIActivityLogic {
    static let hookName = "floqy-notify"
    private static let isoDateLock = NSLock()
    private static let fractionalISOFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let standardISOFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func hookCommand(for agent: AIAgentKind, state: AIAgentEventState, token: String? = nil) -> String {
        let tokenQuery = (token?.isEmpty == false) ? "&token=\(token!)" : ""
        return "pgrep -x Floqy >/dev/null 2>&1 && open -g \"floqy://ai?agent=\(agent.rawValue)&state=\(state.rawValue)\(tokenQuery)\" >/dev/null 2>&1; printf '{}'"
    }

    static func formatElapsedSeconds(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        let mins = clamped / 60
        let secs = clamped % 60
        if mins > 0 {
            return "\(mins)m \(secs)s"
        }
        return "\(secs)s"
    }

    static func applyEvent(
        _ event: AIAgentEvent,
        to sessions: [ActiveAISession],
        now: Date = Date()
    ) -> (sessions: [ActiveAISession], completedDurationSeconds: Int?) {
        var next = sessions

        switch event.state {
        case .working, .permission:
            if let idx = next.firstIndex(where: { $0.agent == event.agent }) {
                let existing = next[idx]
                next[idx] = ActiveAISession(
                    agent: event.agent,
                    state: event.state,
                    startedAt: existing.startedAt
                )
            } else {
                next.append(ActiveAISession(agent: event.agent, state: event.state, startedAt: now))
            }
            return (next, nil)

        case .done:
            guard let idx = next.firstIndex(where: { $0.agent == event.agent }) else {
                return (next, nil)
            }
            let existing = next.remove(at: idx)
            let duration = max(1, Int(now.timeIntervalSince(existing.startedAt).rounded()))
            return (next, duration)
        }
    }

    static func parseIncomingURL(_ url: URL, expectedToken: String? = nil) -> AIAgentEvent? {
        guard url.scheme?.lowercased() == "floqy",
              url.host?.lowercased() == "ai",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else {
            return nil
        }

        let values = Dictionary(items.compactMap { item -> (String, String)? in
            guard let val = item.value else { return nil }
            return (item.name, val)
        }, uniquingKeysWith: { _, latest in latest })

        if let expectedToken, !HookTokenStore.matches(candidate: values["token"], expected: expectedToken) {
            return nil
        }

        guard let rawAgent = values["agent"],
              let agent = AIAgentKind(rawValue: rawAgent),
              let rawState = values["state"],
              let state = AIAgentEventState(rawValue: rawState) else {
            return nil
        }
        return AIAgentEvent(agent: agent, state: state)
    }

    static func configFileURL(for agent: AIAgentKind, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        switch agent {
        case .antigravity:
            return homeDirectory.appendingPathComponent(".gemini/config/hooks.json")
        case .geminiCLI:
            return homeDirectory.appendingPathComponent(".gemini/settings.json")
        case .claudeCode:
            return homeDirectory.appendingPathComponent(".claude/settings.json")
        case .claudeDesktop:
            return nil
        }
    }

    static func isHookInstalled(in jsonString: String?, for agent: AIAgentKind) -> Bool {
        guard agent.supportsHook,
              let root = parseRootDictionary(jsonString) else {
            return false
        }

        switch agent {
        case .antigravity:
            return root[hookName] != nil
        case .geminiCLI:
            return hasHookGroup(in: root, eventKey: "AfterAgent", agent: agent)
                && hasHookGroup(in: root, eventKey: "BeforeAgent", agent: agent)
        case .claudeCode:
            return hasHookGroup(in: root, eventKey: "Stop", agent: agent)
                && hasHookGroup(in: root, eventKey: "UserPromptSubmit", agent: agent)
        case .claudeDesktop:
            return false
        }
    }

    static func upsertHook(in existingJSON: String?, for agent: AIAgentKind, token: String? = nil) -> String? {
        guard agent.supportsHook,
              var root = parseRootDictionary(existingJSON, allowEmpty: true) else {
            return nil
        }

        switch agent {
        case .antigravity:
            let entry: [String: Any] = [
                "enabled": true,
                "PreInvocation": [
                    ["type": "command", "command": hookCommand(for: .antigravity, state: .working, token: token), "timeout": 5]
                ],
                "Stop": [
                    ["type": "command", "command": hookCommand(for: .antigravity, state: .done, token: token), "timeout": 5]
                ]
            ]
            root[hookName] = entry

        case .geminiCLI:
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            hooks["BeforeAgent"] = replacingFloqyGroup(
                in: hooks["BeforeAgent"] as? [[String: Any]] ?? [],
                agent: .geminiCLI,
                newGroup: [
                    "matcher": "*",
                    "hooks": [[
                        "name": hookName,
                        "type": "command",
                        "command": hookCommand(for: .geminiCLI, state: .working, token: token)
                    ]]
                ]
            )
            hooks["AfterAgent"] = replacingFloqyGroup(
                in: hooks["AfterAgent"] as? [[String: Any]] ?? [],
                agent: .geminiCLI,
                newGroup: [
                    "matcher": "*",
                    "hooks": [[
                        "name": hookName,
                        "type": "command",
                        "command": hookCommand(for: .geminiCLI, state: .done, token: token)
                    ]]
                ]
            )
            root["hooks"] = hooks

        case .claudeCode:
            var hooks = root["hooks"] as? [String: Any] ?? [:]
            hooks["UserPromptSubmit"] = replacingFloqyGroup(
                in: hooks["UserPromptSubmit"] as? [[String: Any]] ?? [],
                agent: .claudeCode,
                newGroup: [
                    "hooks": [[
                        "type": "command",
                        "command": hookCommand(for: .claudeCode, state: .working, token: token)
                    ]]
                ]
            )
            hooks["PreToolUse"] = replacingFloqyGroup(
                in: hooks["PreToolUse"] as? [[String: Any]] ?? [],
                agent: .claudeCode,
                newGroup: [
                    "matcher": "*",
                    "hooks": [[
                        "type": "command",
                        "command": hookCommand(for: .claudeCode, state: .working, token: token)
                    ]]
                ]
            )
            hooks["PermissionRequest"] = replacingFloqyGroup(
                in: hooks["PermissionRequest"] as? [[String: Any]] ?? [],
                agent: .claudeCode,
                newGroup: [
                    "hooks": [[
                        "type": "command",
                        "command": hookCommand(for: .claudeCode, state: .permission, token: token)
                    ]]
                ]
            )
            hooks["Stop"] = replacingFloqyGroup(
                in: hooks["Stop"] as? [[String: Any]] ?? [],
                agent: .claudeCode,
                newGroup: [
                    "hooks": [[
                        "type": "command",
                        "command": hookCommand(for: .claudeCode, state: .done, token: token)
                    ]]
                ]
            )
            root["hooks"] = hooks

        case .claudeDesktop:
            return nil
        }

        return serializeJSON(root)
    }

    static func removeHook(from existingJSON: String?, for agent: AIAgentKind) -> String? {
        guard agent.supportsHook,
              var root = parseRootDictionary(existingJSON, allowEmpty: true) else {
            return nil
        }

        switch agent {
        case .antigravity:
            root.removeValue(forKey: hookName)

        case .geminiCLI:
            if var hooks = root["hooks"] as? [String: Any] {
                for key in ["BeforeAgent", "AfterAgent"] {
                    let filtered = stripFloqyGroups(in: hooks[key] as? [[String: Any]] ?? [], agent: .geminiCLI)
                    if filtered.isEmpty {
                        hooks.removeValue(forKey: key)
                    } else {
                        hooks[key] = filtered
                    }
                }
                if hooks.isEmpty {
                    root.removeValue(forKey: "hooks")
                } else {
                    root["hooks"] = hooks
                }
            }

        case .claudeCode:
            if var hooks = root["hooks"] as? [String: Any] {
                for key in ["UserPromptSubmit", "PreToolUse", "PermissionRequest", "Stop"] {
                    let filtered = stripFloqyGroups(in: hooks[key] as? [[String: Any]] ?? [], agent: .claudeCode)
                    if filtered.isEmpty {
                        hooks.removeValue(forKey: key)
                    } else {
                        hooks[key] = filtered
                    }
                }
                if hooks.isEmpty {
                    root.removeValue(forKey: "hooks")
                } else {
                    root["hooks"] = hooks
                }
            }

        case .claudeDesktop:
            return nil
        }

        return serializeJSON(root)
    }

    private static let usageMarkerData = Data("\"usage\"".utf8)

    static func parseClaudeJSONLUsage(jsonlContent: String, since: Date) -> LocalTokenUsageSummary {
        var totals = (input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cost: 0.0)
        for line in jsonlContent.components(separatedBy: .newlines) {
            guard !line.isEmpty, let data = line.data(using: .utf8) else { continue }
            accumulateClaudeUsageLine(data, since: since, totals: &totals)
        }
        return LocalTokenUsageSummary(
            inputTokens: totals.input,
            outputTokens: totals.output,
            cacheReadTokens: totals.cacheRead,
            cacheWriteTokens: totals.cacheWrite,
            estimatedCostUSD: totals.cost
        )
    }

    static func parseClaudeJSONLUsage(
        fileURL: URL,
        since: Date,
        chunkSize: Int = 65_536,
        maxLineBytes: Int = 1_048_576
    ) -> LocalTokenUsageSummary {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return .empty
        }
        defer { try? handle.close() }

        var totals = (input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cost: 0.0)
        var lineBuffer = Data()
        var discardingOversizedLine = false
        let newline: UInt8 = 0x0A
        let clampedChunkSize = max(1, chunkSize)

        while autoreleasepool(invoking: {
            let chunk = (try? handle.read(upToCount: clampedChunkSize)) ?? Data()
            guard !chunk.isEmpty else { return false }

            var searchStart = chunk.startIndex
            while let nlIndex = chunk[searchStart...].firstIndex(of: newline) {
                let slice = chunk[searchStart..<nlIndex]
                if !discardingOversizedLine {
                    if lineBuffer.isEmpty {
                        accumulateClaudeUsageLine(Data(slice), since: since, totals: &totals)
                    } else if lineBuffer.count + slice.count <= maxLineBytes {
                        lineBuffer.append(contentsOf: slice)
                        accumulateClaudeUsageLine(lineBuffer, since: since, totals: &totals)
                    }
                }
                lineBuffer.removeAll(keepingCapacity: true)
                discardingOversizedLine = false
                searchStart = chunk.index(after: nlIndex)
            }

            if searchStart < chunk.endIndex && !discardingOversizedLine {
                let tail = chunk[searchStart...]
                if lineBuffer.count + tail.count > maxLineBytes {
                    discardingOversizedLine = true
                    lineBuffer.removeAll(keepingCapacity: false)
                } else {
                    lineBuffer.append(contentsOf: tail)
                }
            }
            return true
        }) {}

        if !discardingOversizedLine && !lineBuffer.isEmpty {
            accumulateClaudeUsageLine(lineBuffer, since: since, totals: &totals)
        }

        return LocalTokenUsageSummary(
            inputTokens: totals.input,
            outputTokens: totals.output,
            cacheReadTokens: totals.cacheRead,
            cacheWriteTokens: totals.cacheWrite,
            estimatedCostUSD: totals.cost
        )
    }

    private static func accumulateClaudeUsageLine(
        _ rawLineData: Data,
        since: Date,
        totals: inout (input: Int, output: Int, cacheRead: Int, cacheWrite: Int, cost: Double)
    ) {
        guard !rawLineData.isEmpty,
              rawLineData.range(of: usageMarkerData) != nil,
              let obj = try? JSONSerialization.jsonObject(with: rawLineData) as? [String: Any],
              let timestampString = obj["timestamp"] as? String else {
            return
        }

        isoDateLock.lock()
        let parsedDate = fractionalISOFormatter.date(from: timestampString)
            ?? standardISOFormatter.date(from: timestampString)
        isoDateLock.unlock()
        guard let entryDate = parsedDate, entryDate >= since,
              let message = obj["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any] else {
            return
        }

        let inTok = usage["input_tokens"] as? Int ?? 0
        let outTok = usage["output_tokens"] as? Int ?? 0
        let readTok = usage["cache_read_input_tokens"] as? Int ?? 0
        let writeTok = usage["cache_creation_input_tokens"] as? Int ?? 0

        totals.input += inTok
        totals.output += outTok
        totals.cacheRead += readTok
        totals.cacheWrite += writeTok

        let model = (message["model"] as? String ?? "").lowercased()
        let (inRate, outRate, readRate, writeRate): (Double, Double, Double, Double) = if model.contains("opus") {
            (15.0, 75.0, 1.5, 18.75)
        } else if model.contains("haiku") {
            (0.8, 4.0, 0.08, 1.0)
        } else {
            // Default Sonnet pricing per 1M tokens
            (3.0, 15.0, 0.3, 3.75)
        }

        totals.cost += (Double(inTok) * inRate
            + Double(outTok) * outRate
            + Double(readTok) * readRate
            + Double(writeTok) * writeRate) / 1_000_000.0
    }

    // MARK: - Private JSON Helpers

    private static func parseRootDictionary(_ jsonString: String?, allowEmpty: Bool = false) -> [String: Any]? {
        let trimmed = jsonString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            return allowEmpty ? [:] : nil
        }
        guard let data = trimmed.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return dict
    }

    private static func serializeJSON(_ dict: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string + "\n"
    }

    private static func hasHookGroup(in root: [String: Any], eventKey: String, agent: AIAgentKind) -> Bool {
        guard let hooks = root["hooks"] as? [String: Any],
              let groups = hooks[eventKey] as? [[String: Any]] else {
            return false
        }
        return groups.contains { isFloqyGroup($0, agent: agent) }
    }

    private static func replacingFloqyGroup(
        in existing: [[String: Any]],
        agent: AIAgentKind,
        newGroup: [String: Any]
    ) -> [[String: Any]] {
        var result = stripFloqyGroups(in: existing, agent: agent)
        result.append(newGroup)
        return result
    }

    private static func stripFloqyGroups(in existing: [[String: Any]], agent: AIAgentKind) -> [[String: Any]] {
        existing.filter { !isFloqyGroup($0, agent: agent) }
    }

    private static func isFloqyGroup(_ group: [String: Any], agent: AIAgentKind) -> Bool {
        guard let handlers = group["hooks"] as? [[String: Any]] else {
            return false
        }
        let marker = "floqy://ai?agent=\(agent.rawValue)"
        return handlers.contains { handler in
            let nameMatch = (handler["name"] as? String) == hookName
            let cmdMatch = (handler["command"] as? String)?.contains(marker) == true
            return nameMatch || cmdMatch
        }
    }
}

/// Snapshot of an open macOS Terminal.app tab/window discovered via AppleScript.
struct TerminalSessionItem: Identifiable, Equatable, Hashable {
    let id: String
    let windowID: Int
    let tabIndex: Int
    let tty: String
    let customTitle: String
    let windowName: String
    let processes: [String]
    let isBusy: Bool

    var displayName: String {
        let custom = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            return custom
        }
        let title = windowName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty {
            return title
        }
        let ttyName = URL(fileURLWithPath: tty).lastPathComponent
        if !ttyName.isEmpty && ttyName != "/" {
            return ttyName
        }
        return "Terminal \(windowID)"
    }

    var activeProcessLabel: String {
        let shells: Set<String> = ["login", "-zsh", "zsh", "-bash", "bash"]
        if let active = processes.last(where: { !shells.contains($0.lowercased()) && !$0.isEmpty }) {
            return active
        }
        return processes.last(where: { !$0.isEmpty }) ?? "zsh"
    }
}

/// Parsed `floqy://terminal` event emitted when a long-running shell command finishes.
struct TerminalCommandEvent: Equatable {
    let command: String
    let exitCode: Int
    let durationSeconds: Int
    let appName: String?

    var succeeded: Bool { exitCode == 0 }
}

/// Pure helpers for Terminal.app snapshot parsing, AppleScript escaping, and long-running command alerts.
enum TerminalSessionLogic {
    static let fieldSeparator = "\u{001F}"
    static let rowSeparator = "\u{001E}"
    static let minimumAlertDurationSeconds = 15
    static let zshHookStartMarker = "# >>> floqy terminal alert >>>"
    static let zshHookEndMarker = "# <<< floqy terminal alert <<<"

    static func parseTerminalURL(_ url: URL, expectedToken: String? = nil) -> TerminalCommandEvent? {
        guard url.scheme?.lowercased() == "floqy",
              url.host?.lowercased() == "terminal",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else {
            return nil
        }

        let values = Dictionary(items.compactMap { item -> (String, String)? in
            guard let val = item.value else { return nil }
            return (item.name, val)
        }, uniquingKeysWith: { _, latest in latest })

        if let expectedToken, !HookTokenStore.matches(candidate: values["token"], expected: expectedToken) {
            return nil
        }

        guard let rawCmd = values["cmd"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawCmd.isEmpty,
              let rawDuration = values["duration"],
              let duration = Int(rawDuration),
              duration >= 1 else {
            return nil
        }

        let cleanCmd = rawCmd.count > 60 ? String(rawCmd.prefix(59)) + "…" : rawCmd
        let exitCode = values["status"].flatMap { Int($0) } ?? 0
        let rawApp = values["app"]?.trimmingCharacters(in: .whitespacesAndNewlines)
        let appName = (rawApp?.isEmpty == false) ? rawApp : nil

        return TerminalCommandEvent(
            command: cleanCmd,
            exitCode: exitCode,
            durationSeconds: duration,
            appName: appName
        )
    }

    static func zshHookSnippet(minSeconds: Int = minimumAlertDurationSeconds, token: String? = nil) -> String {
        let clampedSeconds = max(1, minSeconds)
        let tokenQuery = (token?.isEmpty == false) ? "&token=\(token!)" : ""
        return """
        \(zshHookStartMarker)
        autoload -Uz add-zsh-hook
        _floqy_cmd=""
        _floqy_cmd_start=0
        _floqy_urlencode() {
          emulate -L zsh
          local LC_ALL=C str="$1" out="" i ch hex
          for (( i = 1; i <= ${#str}; i++ )); do
            ch="${str[i]}"
            case "$ch" in
              [A-Za-z0-9._~-]) out+="$ch" ;;
              *) printf -v hex '%%%02X' "'$ch"; out+="$hex" ;;
            esac
          done
          REPLY="$out"
        }
        _floqy_preexec() {
          _floqy_cmd="${1%%$'\\n'*}"
          _floqy_cmd_start=$SECONDS
        }
        _floqy_precmd() {
          local code=$?
          if (( _floqy_cmd_start > 0 )) && [[ -n "$_floqy_cmd" ]]; then
            local dur=$(( SECONDS - _floqy_cmd_start ))
            _floqy_cmd_start=0
            local raw="${_floqy_cmd[1,60]}"
            _floqy_cmd=""
            if (( dur >= \(clampedSeconds) )) && pgrep -x Floqy >/dev/null 2>&1; then
              local REPLY=""
              _floqy_urlencode "$raw"
              local q="$REPLY"
              _floqy_urlencode "${TERM_PROGRAM:-Apple_Terminal}"
              local app="$REPLY"
              open -g "floqy://terminal?cmd=${q}&status=${code}&duration=${dur}&app=${app}\(tokenQuery)" >/dev/null 2>&1 &!
            fi
          fi
        }
        add-zsh-hook preexec _floqy_preexec
        add-zsh-hook precmd _floqy_precmd
        \(zshHookEndMarker)
        """
    }

    static func isZshHookInstalled(in rcContent: String?) -> Bool {
        guard let rcContent else { return false }
        return rcContent.contains(zshHookStartMarker) && rcContent.contains(zshHookEndMarker)
    }

    static func installZshHook(in rcContent: String?, token: String? = nil) -> String {
        let cleaned = removeZshHook(from: rcContent).trimmingCharacters(in: .newlines)
        let snippet = zshHookSnippet(token: token)
        if cleaned.isEmpty {
            return snippet + "\n"
        }
        return cleaned + "\n\n" + snippet + "\n"
    }

    static func removeZshHook(from rcContent: String?) -> String {
        guard let rcContent, !rcContent.isEmpty else { return "" }
        let lines = rcContent.components(separatedBy: "\n")
        var kept: [String] = []
        var skipping = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == zshHookStartMarker {
                skipping = true
                continue
            }
            if skipping {
                if trimmed == zshHookEndMarker {
                    skipping = false
                }
                continue
            }
            kept.append(line)
        }

        let cleaned = kept
            .joined(separator: "\n")
            .replacingOccurrences(of: "\n\n\n+", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .newlines)
        return cleaned.isEmpty ? "" : cleaned + "\n"
    }

    static func parseTerminalSnapshot(_ raw: String) -> [TerminalSessionItem] {
        guard !raw.isEmpty else { return [] }
        var items: [TerminalSessionItem] = []
        var seenIDs: Set<String> = []

        for row in raw.components(separatedBy: rowSeparator) where !row.isEmpty {
            let fields = row.components(separatedBy: fieldSeparator)
            guard fields.count == 7,
                  let windowID = Int(fields[0].trimmingCharacters(in: .whitespacesAndNewlines)),
                  let tabIndex = Int(fields[1].trimmingCharacters(in: .whitespacesAndNewlines)) else {
                continue
            }

            let tty = fields[2].trimmingCharacters(in: .whitespacesAndNewlines)
            let customTitle = fields[3].trimmingCharacters(in: .whitespacesAndNewlines)
            let windowName = fields[4].trimmingCharacters(in: .whitespacesAndNewlines)
            let isBusy = fields[5].trimmingCharacters(in: .whitespacesAndNewlines) == "1"
            let processes = fields[6]
                .components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            let id = tty.isEmpty ? "w\(windowID)-t\(tabIndex)" : tty
            guard seenIDs.insert(id).inserted else { continue }

            items.append(
                TerminalSessionItem(
                    id: id,
                    windowID: windowID,
                    tabIndex: tabIndex,
                    tty: tty,
                    customTitle: customTitle,
                    windowName: windowName,
                    processes: processes,
                    isBusy: isBusy
                )
            )
        }

        return items
    }

    static func escapeAppleScriptString(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
