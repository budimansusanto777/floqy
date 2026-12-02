// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

/// Battery charge state parsed from macOS IOKit power sources.
struct BatteryStatus: Equatable {
    let percentage: Int
    let isCharging: Bool
    let isPluggedIn: Bool
    let timeToFullMinutes: Int?

    var formattedETA: String? {
        guard let mins = timeToFullMinutes, mins > 0, mins <= 1440 else { return nil }
        if mins < 60 {
            return "\(mins)m to full"
        }
        let hours = mins / 60
        let remainder = mins % 60
        return remainder > 0 ? "\(hours)h \(remainder)m to full" : "\(hours)h to full"
    }
}

/// Connected audio output headphone metadata.
struct HeadphoneStatus: Equatable {
    let name: String
    let batteryPercent: Int?
    let isAirPods: Bool
}

/// Device category used to pick a semantic icon for paired Bluetooth accessories.
enum BluetoothDeviceKind: String, Equatable, Hashable {
    case airpods
    case headphones
    case speaker
    case mouse
    case keyboard
    case trackpad
    case other

    var systemImage: String {
        switch self {
        case .airpods: return "airpodspro"
        case .headphones: return "headphones"
        case .speaker: return "hifispeaker"
        case .mouse: return "computermouse"
        case .keyboard: return "keyboard"
        case .trackpad: return "hand.tap"
        case .other: return HardwareStatusLogic.bluetoothSymbolToken
        }
    }
}

/// Battery percentages parsed from Apple HID registry entries for a Bluetooth device.
struct BluetoothBatteryInfo: Equatable, Hashable {
    let primaryPercent: Int?
    let leftPercent: Int?
    let rightPercent: Int?
    let casePercent: Int?

    static let empty = BluetoothBatteryInfo(
        primaryPercent: nil,
        leftPercent: nil,
        rightPercent: nil,
        casePercent: nil
    )

    var badgePercent: Int? {
        if let primaryPercent {
            return primaryPercent
        }
        return [leftPercent, rightPercent].compactMap { $0 }.min()
    }

    var formattedSummary: String? {
        var splitParts: [String] = []
        if let leftPercent { splitParts.append("L\(leftPercent)%") }
        if let rightPercent { splitParts.append("R\(rightPercent)%") }
        if let casePercent { splitParts.append("C\(casePercent)%") }
        if !splitParts.isEmpty {
            return splitParts.joined(separator: " · ")
        }
        if let primaryPercent {
            return "\(primaryPercent)%"
        }
        return nil
    }
}

/// Paired Bluetooth device state surfaced in the Home quick-connect menu.
struct BluetoothDeviceStatus: Equatable, Identifiable, Hashable {
    var id: String {
        let normalized = HardwareStatusLogic.normalizedBluetoothAddress(address)
        return normalized.isEmpty ? name.lowercased() : normalized
    }

    let address: String
    let name: String
    let kind: BluetoothDeviceKind
    let isConnected: Bool
    let battery: BluetoothBatteryInfo
}

/// Raw battery properties extracted from an IOKit AppleDeviceManagementHIDEventService entry.
struct HIDBatteryRecord: Equatable {
    let product: String
    let deviceAddress: String
    let batteryPercent: Int?
    let leftPercent: Int?
    let rightPercent: Int?
    let casePercent: Int?
}

/// Low battery severity threshold crossed while discharging.
enum LowBatteryLevel: Int, Equatable, Hashable {
    case warning = 20
    case critical = 10

    var isCritical: Bool { self == .critical }
}

/// Pure edge-detection and classification rules for macOS battery and headphone hardware alerts.
enum HardwareStatusLogic {
    static let lowBatteryWarningThreshold = 20
    static let lowBatteryCriticalThreshold = 10
    static let bluetoothSymbolToken = "floqy.bluetooth"

    private static let headphoneKeywords = [
        "airpods", "headphone", "headset", "beats", "earbuds",
        "buds", "bose", "qc", "wh-", "wf-", "momentum", "sony"
    ]

    private static let builtInKeywords = [
        "macbook", "built-in", "imac", "studio display", "hdmi", "displayport"
    ]

    static func shouldTriggerChargingCard(previous: BatteryStatus?, current: BatteryStatus) -> Bool {
        guard let previous else { return false }
        return (!previous.isPluggedIn && current.isPluggedIn) || (!previous.isCharging && current.isCharging)
    }

    static func lowBatteryAlertToTrigger(
        previous: BatteryStatus?,
        current: BatteryStatus,
        lastAlertedThreshold: Int?
    ) -> (level: LowBatteryLevel?, nextAlertedThreshold: Int?) {
        if current.isCharging || current.isPluggedIn || current.percentage > lowBatteryWarningThreshold {
            return (nil, nil)
        }
        let target: LowBatteryLevel = current.percentage <= lowBatteryCriticalThreshold ? .critical : .warning
        guard previous != nil else {
            // Seed baseline silently on launch so we do not flash immediately, while still alerting on a drop to critical.
            return (nil, target.rawValue)
        }
        if lastAlertedThreshold == nil || target.rawValue < lastAlertedThreshold! {
            return (target, target.rawValue)
        }
        return (nil, lastAlertedThreshold)
    }

    static func headphoneLowBatteryAlertToTrigger(
        deviceName: String?,
        batteryPercent: Int?,
        lastDeviceName: String?,
        lastAlertedThreshold: Int?
    ) -> (level: LowBatteryLevel?, nextDeviceName: String?, nextAlertedThreshold: Int?) {
        guard let deviceName else {
            return (nil, nil, nil)
        }
        let effectiveLast = (deviceName == lastDeviceName) ? lastAlertedThreshold : nil
        guard let pct = batteryPercent else {
            return (nil, deviceName, effectiveLast)
        }
        if pct > lowBatteryWarningThreshold {
            return (nil, deviceName, nil)
        }
        let target: LowBatteryLevel = pct <= lowBatteryCriticalThreshold ? .critical : .warning
        if effectiveLast == nil || target.rawValue < effectiveLast! {
            return (target, deviceName, target.rawValue)
        }
        return (nil, deviceName, effectiveLast)
    }

    static func isAirPodsName(_ name: String) -> Bool {
        name.lowercased().contains("airpods")
    }

    static func isLikelyHeadphoneDevice(
        name: String,
        isBluetooth: Bool,
        isWiredHeadphonePort: Bool
    ) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        if isBluetooth || isWiredHeadphonePort {
            return true
        }
        if builtInKeywords.contains(where: { lower.contains($0) }) {
            return false
        }
        return headphoneKeywords.contains(where: { lower.contains($0) })
    }

    static func shouldTriggerHeadphoneCard(previousDeviceName: String?, current: HeadphoneStatus?) -> Bool {
        guard let previousDeviceName, let current else { return false }
        return current.name != previousDeviceName
    }

    static func normalizedBluetoothAddress(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "-", with: "")
    }

    static func classifyBluetoothDeviceKind(
        name: String,
        deviceClassMajor: UInt32,
        deviceClassMinor: UInt32
    ) -> BluetoothDeviceKind {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("airpods") { return .airpods }
        if lower.contains("trackpad") { return .trackpad }
        if lower.contains("mouse") || lower.contains("mx master") || lower.contains("mx anywhere") {
            return .mouse
        }
        if lower.contains("keyboard") || lower.contains("keychron") { return .keyboard }
        if lower.contains("speaker") || lower.contains("soundlink") || lower.contains("soundcore") || lower.contains("jbl") {
            return .speaker
        }
        if headphoneKeywords.contains(where: { lower.contains($0) }) { return .headphones }

        if deviceClassMajor == 4 {
            // Audio/Video CoD minor codes: 5 loudspeaker, 7 portable audio, 10 hi-fi.
            if deviceClassMinor == 5 || deviceClassMinor == 7 || deviceClassMinor == 10 {
                return .speaker
            }
            return .headphones
        }
        if deviceClassMajor == 5 {
            let peripheralGroup = deviceClassMinor & 0x30
            if peripheralGroup == 0x20 { return .mouse }
            if peripheralGroup == 0x10 || peripheralGroup == 0x30 { return .keyboard }
        }
        return .other
    }

    static func matchHIDBattery(
        records: [HIDBatteryRecord],
        deviceName: String,
        deviceAddress: String
    ) -> BluetoothBatteryInfo {
        let targetAddr = normalizedBluetoothAddress(deviceAddress)
        let targetName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let matched = records.first(where: {
            !targetAddr.isEmpty && normalizedBluetoothAddress($0.deviceAddress) == targetAddr
        }) ?? records.first(where: {
            let product = $0.product.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return !product.isEmpty && !targetName.isEmpty && (targetName.contains(product) || product.contains(targetName))
        }) ?? records.first(where: {
            isAirPodsName(targetName) && isAirPodsName($0.product)
        })

        guard let matched else { return .empty }
        return BluetoothBatteryInfo(
            primaryPercent: matched.batteryPercent.map { min(100, max(0, $0)) },
            leftPercent: matched.leftPercent.map { min(100, max(0, $0)) },
            rightPercent: matched.rightPercent.map { min(100, max(0, $0)) },
            casePercent: matched.casePercent.map { min(100, max(0, $0)) }
        )
    }

    static func sortBluetoothDevices(_ devices: [BluetoothDeviceStatus]) -> [BluetoothDeviceStatus] {
        devices.sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected {
                return lhs.isConnected && !rhs.isConnected
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    static func bluetoothTileBadgeText(
        isBluetoothEnabled: Bool,
        devices: [BluetoothDeviceStatus],
        activeHeadphone: HeadphoneStatus?
    ) -> String {
        guard isBluetoothEnabled else { return "Off" }
        if let pct = activeHeadphone?.batteryPercent {
            return "\(pct)%"
        }
        if let connectedWithBattery = devices.first(where: { $0.isConnected && $0.battery.badgePercent != nil }),
           let pct = connectedWithBattery.battery.badgePercent {
            return "\(pct)%"
        }
        if activeHeadphone != nil || devices.contains(where: { $0.isConnected }) {
            return "On"
        }
        return "BT"
    }

    static func bluetoothTileSymbol(
        isBluetoothEnabled: Bool,
        devices: [BluetoothDeviceStatus],
        activeHeadphone: HeadphoneStatus?
    ) -> String {
        guard isBluetoothEnabled else { return bluetoothSymbolToken }
        if let activeHeadphone {
            return activeHeadphone.isAirPods ? "airpodspro" : "headphones"
        }
        if let connected = devices.first(where: { $0.isConnected }) {
            return connected.kind.systemImage
        }
        return bluetoothSymbolToken
    }

    static func formatMacBatteryMenuLine(_ battery: BatteryStatus?) -> String {
        guard let battery else {
            return "This Mac: AC Power"
        }
        if battery.isCharging {
            if let eta = battery.formattedETA {
                return "This Mac: \(battery.percentage)% · Charging (\(eta))"
            }
            return "This Mac: \(battery.percentage)% · Charging"
        }
        if battery.isPluggedIn {
            return "This Mac: \(battery.percentage)% · Plugged In"
        }
        return "This Mac: \(battery.percentage)% · On Battery"
    }

    static func formatBluetoothMenuRow(_ device: BluetoothDeviceStatus) -> String {
        if device.isConnected, let summary = device.battery.formattedSummary {
            return "\(device.name)  (\(summary))"
        }
        return device.name
    }
}

/// Selectable keep-awake durations for Floqy's built-in Caffeine mode.
enum CaffeineDuration: String, CaseIterable, Identifiable, Hashable {
    case indefinite
    case minutes30
    case hours1
    case hours2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .indefinite: return "Indefinite (∞)"
        case .minutes30: return "30 minutes"
        case .hours1: return "1 hour"
        case .hours2: return "2 hours"
        }
    }

    var shortLabel: String {
        switch self {
        case .indefinite: return "∞"
        case .minutes30: return "30m"
        case .hours1: return "1h"
        case .hours2: return "2h"
        }
    }

    var seconds: Int? {
        switch self {
        case .indefinite: return nil
        case .minutes30: return 1800
        case .hours1: return 3600
        case .hours2: return 7200
        }
    }
}

/// Pure formatting and countdown rules for Keep-Awake (Caffeine) state.
enum CaffeineLogic {
    static func remainingSeconds(endsAt: Date?, now: Date) -> Int? {
        guard let endsAt else { return nil }
        return max(0, Int(ceil(endsAt.timeIntervalSince(now))))
    }

    static func isExpired(endsAt: Date?, now: Date) -> Bool {
        guard let endsAt else { return false }
        return now >= endsAt
    }

    static func compactBadgeText(isActive: Bool, duration: CaffeineDuration, remainingSeconds: Int?) -> String {
        guard isActive else { return "Off" }
        if duration == .indefinite || remainingSeconds == nil {
            return "∞"
        }
        let secs = max(0, remainingSeconds!)
        if secs == 0 { return "0m" }
        if secs < 60 { return "\(secs)s" }
        let totalMins = Int(ceil(Double(secs) / 60.0))
        if totalMins < 60 { return "\(totalMins)m" }
        let h = totalMins / 60
        let m = totalMins % 60
        return m == 0 ? "\(h)h" : "\(h)h\(m)m"
    }
}
