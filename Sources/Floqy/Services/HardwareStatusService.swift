// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import CoreAudio
import Foundation
import IOBluetooth
import IOKit
import IOKit.ps

enum BluetoothToggleOutcome: Equatable {
    case connected(name: String)
    case disconnected(name: String)
    case bluetoothOff
    case deviceNotFound
    case failed(name: String)
}

private let floqyPowerSourceCallback: IOPowerSourceCallbackType = { context in
    guard let context else { return }
    let service = Unmanaged<HardwareStatusService>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in
        service.handlePowerSourceChange()
    }
}

/// Observes macOS battery power-source callbacks and CoreAudio default headphone route changes with zero idle polling.
@MainActor
final class HardwareStatusService: ObservableObject {
    private static let bluetoothRequestedKey = "floqy.hardware.bluetoothAccessRequested"

    @Published private(set) var battery: BatteryStatus?
    @Published private(set) var headphones: HeadphoneStatus?
    @Published private(set) var isBluetoothPoweredOn: Bool = true
    @Published private(set) var bluetoothDevices: [BluetoothDeviceStatus] = []
    @Published private(set) var busyBluetoothAddress: String?

    var onChargingConnected: ((BatteryStatus) -> Void)?
    var onHeadphonesConnected: ((HeadphoneStatus) -> Void)?
    var onLowBattery: ((BatteryStatus, LowBatteryLevel) -> Void)?
    var onHeadphoneLowBattery: ((HeadphoneStatus, LowBatteryLevel) -> Void)?

    private var powerRunLoopSource: CFRunLoopSource?
    private var audioListenerBlock: AudioObjectPropertyListenerBlock?
    private var lastObservedOutputName: String?
    private var lastBatteryAlertThreshold: Int?
    private var lastHeadphoneAlertDevice: String?
    private var lastHeadphoneAlertThreshold: Int?
    private var isBluetoothHeadphoneConnected = false
    private var headphoneBatteryTimer: Timer?
    private var isStarted = false
    private var isDisplayAsleep = false

    deinit {
        headphoneBatteryTimer?.invalidate()
        if let source = powerRunLoopSource {
            CFRunLoopSourceInvalidate(source)
        }
        if let block = audioListenerBlock {
            var address = Self.defaultOutputPropertyAddress
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                DispatchQueue.main,
                block
            )
        }
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        // Capture initial baseline silently so app launch never flashes false connection cards.
        let initialBattery = Self.readBatteryStatus()
        battery = initialBattery
        if let initialBattery {
            lastBatteryAlertThreshold = HardwareStatusLogic.lowBatteryAlertToTrigger(
                previous: nil,
                current: initialBattery,
                lastAlertedThreshold: nil
            ).nextAlertedThreshold
        } else {
            lastBatteryAlertThreshold = nil
        }

        let initialAudio = Self.readAudioRoute()
        lastObservedOutputName = initialAudio.deviceName
        headphones = initialAudio.headphones
        isBluetoothHeadphoneConnected = initialAudio.headphones != nil && initialAudio.isBluetooth
        if let initialHeadphones = initialAudio.headphones, initialAudio.isBluetooth {
            let eval = HardwareStatusLogic.headphoneLowBatteryAlertToTrigger(
                deviceName: initialHeadphones.name,
                batteryPercent: initialHeadphones.batteryPercent,
                lastDeviceName: nil,
                lastAlertedThreshold: nil
            )
            lastHeadphoneAlertDevice = eval.nextDeviceName
            lastHeadphoneAlertThreshold = eval.nextAlertedThreshold
        } else {
            lastHeadphoneAlertDevice = nil
            lastHeadphoneAlertThreshold = nil
        }

        registerPowerSourceObserver()
        registerAudioOutputObserver()
        syncHeadphoneBatteryTimer()

        if UserDefaults.standard.bool(forKey: Self.bluetoothRequestedKey) {
            refreshBluetoothDevices(markRequested: false)
        }
    }

    func stop() {
        isStarted = false
        headphoneBatteryTimer?.invalidate()
        headphoneBatteryTimer = nil
        if let source = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
            CFRunLoopSourceInvalidate(source)
            powerRunLoopSource = nil
        }
        if let block = audioListenerBlock {
            var address = Self.defaultOutputPropertyAddress
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                DispatchQueue.main,
                block
            )
            audioListenerBlock = nil
        }
    }

    func setDisplayAsleep(_ asleep: Bool) {
        guard isDisplayAsleep != asleep else { return }
        isDisplayAsleep = asleep
        if asleep {
            headphoneBatteryTimer?.invalidate()
            headphoneBatteryTimer = nil
        } else {
            syncHeadphoneBatteryTimer()
            if isBluetoothHeadphoneConnected {
                pollHeadphoneBattery()
            }
        }
    }

    // MARK: - Observers

    nonisolated private static var defaultOutputPropertyAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func registerPowerSourceObserver() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let unmanagedSource = IOPSNotificationCreateRunLoopSource(floqyPowerSourceCallback, context) else {
            return
        }
        let source = unmanagedSource.takeRetainedValue()
        powerRunLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func registerAudioOutputObserver() {
        var address = Self.defaultOutputPropertyAddress
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.handleAudioOutputChange()
            }
        }
        audioListenerBlock = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
    }

    // MARK: - Event Handling

    fileprivate func handlePowerSourceChange() {
        guard let current = Self.readBatteryStatus() else { return }
        let previous = battery
        battery = current
        if HardwareStatusLogic.shouldTriggerChargingCard(previous: previous, current: current) {
            onChargingConnected?(current)
        }
        let lowEval = HardwareStatusLogic.lowBatteryAlertToTrigger(
            previous: previous,
            current: current,
            lastAlertedThreshold: lastBatteryAlertThreshold
        )
        lastBatteryAlertThreshold = lowEval.nextAlertedThreshold
        if let level = lowEval.level {
            onLowBattery?(current, level)
        }
    }

    private func handleAudioOutputChange() {
        let route = Self.readAudioRoute()
        let previousName = lastObservedOutputName
        lastObservedOutputName = route.deviceName
        headphones = route.headphones
        isBluetoothHeadphoneConnected = route.headphones != nil && route.isBluetooth

        if HardwareStatusLogic.shouldTriggerHeadphoneCard(previousDeviceName: previousName, current: route.headphones) {
            if let initial = route.headphones {
                onHeadphonesConnected?(initial)
                if route.isBluetooth {
                    let seed = HardwareStatusLogic.headphoneLowBatteryAlertToTrigger(
                        deviceName: initial.name,
                        batteryPercent: initial.batteryPercent,
                        lastDeviceName: nil,
                        lastAlertedThreshold: nil
                    )
                    lastHeadphoneAlertDevice = seed.nextDeviceName
                    lastHeadphoneAlertThreshold = seed.nextAlertedThreshold
                } else {
                    lastHeadphoneAlertDevice = nil
                    lastHeadphoneAlertThreshold = nil
                }
            }
        } else if route.headphones == nil {
            lastHeadphoneAlertDevice = nil
            lastHeadphoneAlertThreshold = nil
        }

        syncHeadphoneBatteryTimer()
        if UserDefaults.standard.bool(forKey: Self.bluetoothRequestedKey) {
            refreshBluetoothDevices(markRequested: false)
        }
    }

    func refreshBluetoothIfAuthorized() {
        guard UserDefaults.standard.bool(forKey: Self.bluetoothRequestedKey) else { return }
        refreshBluetoothDevices(markRequested: false)
    }

    func refreshBluetoothDevices(markRequested: Bool = true) {
        if markRequested {
            UserDefaults.standard.set(true, forKey: Self.bluetoothRequestedKey)
        }
        let snapshot = Self.readBluetoothSnapshot()
        isBluetoothPoweredOn = snapshot.isPoweredOn
        bluetoothDevices = snapshot.devices
        if let latestBattery = Self.readBatteryStatus() {
            battery = latestBattery
        }
    }

    func toggleBluetoothConnection(
        address: String,
        completion: @escaping @MainActor (BluetoothToggleOutcome) -> Void
    ) {
        UserDefaults.standard.set(true, forKey: Self.bluetoothRequestedKey)
        refreshBluetoothDevices(markRequested: false)

        guard isBluetoothPoweredOn else {
            completion(.bluetoothOff)
            return
        }
        guard let target = bluetoothDevices.first(where: {
            HardwareStatusLogic.normalizedBluetoothAddress($0.address) == HardwareStatusLogic.normalizedBluetoothAddress(address)
        }) else {
            completion(.deviceNotFound)
            return
        }

        let targetName = target.name
        let shouldDisconnect = target.isConnected
        let rawAddress = target.address
        busyBluetoothAddress = rawAddress

        // IOBluetooth connection calls block synchronously, so run them off the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status: IOReturn
            if let device = IOBluetoothDevice(addressString: rawAddress) {
                status = shouldDisconnect
                    ? device.closeConnection()
                    : device.openConnection(nil, withPageTimeout: 8000, authenticationRequired: false)
            } else {
                status = kIOReturnNotFound
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.busyBluetoothAddress = nil
                self.refreshBluetoothDevices(markRequested: false)
                self.handleAudioOutputChange()
                if status == kIOReturnSuccess {
                    completion(shouldDisconnect ? .disconnected(name: targetName) : .connected(name: targetName))
                } else if status == kIOReturnNotFound {
                    completion(.deviceNotFound)
                } else {
                    completion(.failed(name: targetName))
                }
            }
        }
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    private func syncHeadphoneBatteryTimer() {
        headphoneBatteryTimer?.invalidate()
        headphoneBatteryTimer = nil
        guard isBluetoothHeadphoneConnected, !isDisplayAsleep else { return }

        headphoneBatteryTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollHeadphoneBattery()
            }
        }
    }

    private func pollHeadphoneBattery() {
        guard isBluetoothHeadphoneConnected, let current = headphones else {
            syncHeadphoneBatteryTimer()
            return
        }
        let updatedPercent = Self.readBluetoothBatteryPercent(matchingName: current.name)
        let updated = HeadphoneStatus(name: current.name, batteryPercent: updatedPercent, isAirPods: current.isAirPods)
        headphones = updated

        let eval = HardwareStatusLogic.headphoneLowBatteryAlertToTrigger(
            deviceName: updated.name,
            batteryPercent: updated.batteryPercent,
            lastDeviceName: lastHeadphoneAlertDevice,
            lastAlertedThreshold: lastHeadphoneAlertThreshold
        )
        lastHeadphoneAlertDevice = eval.nextDeviceName
        lastHeadphoneAlertThreshold = eval.nextAlertedThreshold
        if let level = eval.level {
            onHeadphoneLowBattery?(updated, level)
        }
    }

    // MARK: - IOKit & CoreAudio Readers

    private static func readBatteryStatus() -> BatteryStatus? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  let type = desc[kIOPSTypeKey as String] as? String,
                  type == (kIOPSInternalBatteryType as String) else {
                continue
            }

            let current = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
            let maxCapacity = max(1, desc[kIOPSMaxCapacityKey as String] as? Int ?? 100)
            let pct = min(100, max(0, Int((Double(current) / Double(maxCapacity) * 100).rounded())))
            let isCharging = desc[kIOPSIsChargingKey as String] as? Bool ?? false
            let sourceState = desc[kIOPSPowerSourceStateKey as String] as? String
            let isPluggedIn = sourceState == (kIOPSACPowerValue as String)
            let timeToFull = desc[kIOPSTimeToFullChargeKey as String] as? Int

            return BatteryStatus(
                percentage: pct,
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                timeToFullMinutes: timeToFull
            )
        }
        return nil
    }

    private static func readAudioRoute() -> (deviceName: String?, headphones: HeadphoneStatus?, isBluetooth: Bool) {
        var address = defaultOutputPropertyAddress
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != AudioDeviceID(kAudioObjectUnknown) else {
            return (nil, nil, false)
        }

        let name = readDeviceName(deviceID: deviceID) ?? "Audio Device"
        let transport = readDeviceTransportType(deviceID: deviceID)
        let isBluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        let isWiredHeadphone = readIsWiredHeadphonePort(deviceID: deviceID)

        guard HardwareStatusLogic.isLikelyHeadphoneDevice(
            name: name,
            isBluetooth: isBluetooth,
            isWiredHeadphonePort: isWiredHeadphone
        ) else {
            return (name, nil, false)
        }

        let isAirPods = HardwareStatusLogic.isAirPodsName(name)
        let battery = isBluetooth ? readBluetoothBatteryPercent(matchingName: name) : nil
        return (name, HeadphoneStatus(name: name, batteryPercent: battery, isAirPods: isAirPods), isBluetooth)
    }

    private static func readDeviceName(deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfName)
        guard status == noErr, let cfName else { return nil }
        return cfName.takeRetainedValue() as String
    }

    private static func readDeviceTransportType(deviceID: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport)
        return status == noErr ? transport : 0
    }

    private static func readIsWiredHeadphonePort(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDataSource,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return false }
        var sourceCode: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &sourceCode)
        // 'hdpn' = 0x6864_706E (built-in 3.5mm headphone jack)
        return status == noErr && sourceCode == 0x6864_706E
    }

    private static func readBluetoothSnapshot() -> (isPoweredOn: Bool, devices: [BluetoothDeviceStatus]) {
        let powerState = IOBluetoothHostController.default()?.powerState
        let isPoweredOn = powerState == kBluetoothHCIPowerStateON
        let records = readAllHIDBatteryRecords()
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []

        let devices = paired.compactMap { device -> BluetoothDeviceStatus? in
            let address = device.addressString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let rawName = device.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = rawName.isEmpty ? address : rawName
            guard !name.isEmpty else { return nil }

            let kind = HardwareStatusLogic.classifyBluetoothDeviceKind(
                name: name,
                deviceClassMajor: UInt32(device.deviceClassMajor),
                deviceClassMinor: UInt32(device.deviceClassMinor)
            )
            let isConnected = isPoweredOn && device.isConnected()
            let battery = isConnected
                ? HardwareStatusLogic.matchHIDBattery(records: records, deviceName: name, deviceAddress: address)
                : .empty

            return BluetoothDeviceStatus(
                address: address,
                name: name,
                kind: kind,
                isConnected: isConnected,
                battery: battery
            )
        }
        return (isPoweredOn, HardwareStatusLogic.sortBluetoothDevices(devices))
    }

    private static func readAllHIDBatteryRecords() -> [HIDBatteryRecord] {
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService") else {
            return []
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var records: [HIDBatteryRecord] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(entry, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = propsRef?.takeRetainedValue() as? [String: Any] else {
                continue
            }

            let primary = (props["BatteryPercent"] as? Int) ?? (props["BatteryPercentSingle"] as? Int)
            let left = props["BatteryPercentLeft"] as? Int
            let right = props["BatteryPercentRight"] as? Int
            let casePct = props["BatteryPercentCase"] as? Int
            guard primary != nil || left != nil || right != nil || casePct != nil else {
                continue
            }

            let product = props["Product"] as? String ?? ""
            let address = (props["DeviceAddress"] as? String) ?? (props["SerialNumber"] as? String) ?? ""
            records.append(
                HIDBatteryRecord(
                    product: product,
                    deviceAddress: address,
                    batteryPercent: primary,
                    leftPercent: left,
                    rightPercent: right,
                    casePercent: casePct
                )
            )
        }
        return records
    }

    private static func readBluetoothBatteryPercent(matchingName deviceName: String) -> Int? {
        let records = readAllHIDBatteryRecords()
        if let matched = HardwareStatusLogic.matchHIDBattery(
            records: records,
            deviceName: deviceName,
            deviceAddress: ""
        ).badgePercent {
            return matched
        }
        for record in records {
            let product = record.product.lowercased()
            if product.contains("pod") || product.contains("beats") || product.contains("head"),
               let pct = record.batteryPercent {
                return min(100, max(0, pct))
            }
        }
        return nil
    }
}
