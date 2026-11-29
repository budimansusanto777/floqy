// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Combine
import Darwin
import Foundation
import Network

/// Monitors kernel memory pressure, top RAM processes, and active local dev ports.
@MainActor
final class SystemMonitorService: ObservableObject {
    @Published private(set) var snapshot: MemorySnapshot = .empty
    @Published private(set) var topConsumers: [MemoryConsumer] = []
    @Published private(set) var localPorts: [LocalDevPort] = []
    @Published private(set) var isPurging: Bool = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var network: NetworkStatusSnapshot = .initial

    var onStateChanged: (() -> Void)?
    var onNetworkAlert: ((NetworkAlertKind) -> Void)?

    private var memoryTimer: Timer?
    private var processTimer: Timer?
    private var isRefreshingProcesses = false
    private var isSystemTabVisible = false
    private var isDisplayAsleep = false
    private var lastAlertThresholdActive = false
    private var pathMonitor: NWPathMonitor?
    private let pathMonitorQueue = DispatchQueue(label: "com.floqy.system.network", qos: .utility)
    private var lastSettledNetworkStatus: NetworkConnectionStatus?
    private var lastNotifiedNetworkDisconnected = false
    private var currentPathSatisfied = false
    private var currentPathInterface: NetworkInterfaceKind = .none
    private var networkProbeTask: Task<Void, Never>?
    private var lastNetworkProbeAt: Date?

    func start() {
        stop()
        refreshMemory()
        startNetworkMonitor()
        if !isDisplayAsleep {
            startMemoryTimer()
        }
    }

    func stop() {
        memoryTimer?.invalidate()
        memoryTimer = nil
        processTimer?.invalidate()
        processTimer = nil
        networkProbeTask?.cancel()
        networkProbeTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        lastSettledNetworkStatus = nil
        lastNotifiedNetworkDisconnected = false
    }

    func setDisplayAsleep(_ asleep: Bool) {
        guard isDisplayAsleep != asleep else { return }
        isDisplayAsleep = asleep
        if asleep {
            memoryTimer?.invalidate()
            memoryTimer = nil
            processTimer?.invalidate()
            processTimer = nil
            networkProbeTask?.cancel()
            networkProbeTask = nil
        } else {
            refreshMemory()
            startMemoryTimer()
            if isSystemTabVisible {
                startProcessTimer()
            }
            if currentPathSatisfied {
                refreshNetworkStatus(force: false)
            } else {
                applyNetworkStatus(.offline, interface: .none)
            }
        }
    }

    func setSystemTabVisible(_ visible: Bool) {
        guard isSystemTabVisible != visible else { return }
        isSystemTabVisible = visible
        processTimer?.invalidate()
        processTimer = nil

        guard visible, !isDisplayAsleep else { return }
        refreshNetworkStatus(force: false)
        startProcessTimer()
    }

    private func startMemoryTimer() {
        memoryTimer?.invalidate()
        memoryTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshMemory()
            }
        }
    }

    private func startProcessTimer() {
        refreshMemory()
        refreshProcessesAndPorts()
        processTimer?.invalidate()
        processTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshProcessesAndPorts()
            }
        }
    }

    func refreshMemory() {
        let updated = Self.readKernelMemorySnapshot()
        snapshot = updated
        let alertActive = updated.usedPercent >= SystemLogic.ramAlertThresholdPercent
        if alertActive != lastAlertThresholdActive {
            lastAlertThresholdActive = alertActive
            onStateChanged?()
        }
    }

    func refreshProcessesAndPorts() {
        guard !isRefreshingProcesses else { return }
        isRefreshingProcesses = true
        let selfPID = ProcessInfo.processInfo.processIdentifier

        Task { [weak self] in
            let results = await Task.detached(priority: .utility) { () -> ([MemoryConsumer], [LocalDevPort]) in
                let psOutput = Self.runCommand("/bin/ps", arguments: ["-Arcwwwxo", "pid=,rss=,comm="]).stdout
                let lsofOutput = Self.runCommand("/usr/sbin/lsof", arguments: ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"]).stdout
                let consumers = SystemLogic.parseTopMemoryProcesses(psOutput: psOutput, limit: 6, selfPID: selfPID)
                let ports = SystemLogic.parseListeningPorts(lsofOutput: lsofOutput, limit: 10)
                return (consumers, ports)
            }.value

            guard let self else { return }
            self.topConsumers = results.0
            self.localPorts = results.1
            self.isRefreshingProcesses = false
        }
    }

    @discardableResult
    func terminateProcess(pid: Int32, name: String) -> Bool {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        guard pid > 1, pid != selfPID, !SystemLogic.isProtectedProcess(name),
              let liveName = Self.liveProcessName(for: pid),
              !SystemLogic.isProtectedProcess(liveName),
              liveName.caseInsensitiveCompare(name) == .orderedSame else {
            statusMessage = "Cannot quit \(name)"
            return false
        }

        if let runningApp = NSRunningApplication(processIdentifier: pid), runningApp.terminate() {
            schedulePostTerminateRefresh()
            return true
        }

        if Darwin.kill(pid, SIGTERM) == 0 {
            schedulePostTerminateRefresh()
            return true
        }

        statusMessage = "Unable to stop \(name)"
        return false
    }

    private static func liveProcessName(for pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        if length > 0 {
            let path = String(cString: buffer)
            let last = URL(fileURLWithPath: path).lastPathComponent
            if !last.isEmpty {
                return last
            }
        }
        return NSRunningApplication(processIdentifier: pid)?.localizedName
    }

    private func schedulePostTerminateRefresh() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.refreshMemory()
            self?.refreshProcessesAndPorts()
        }
    }

    func openLocalPort(_ port: LocalDevPort) {
        guard port.isHTTP, let url = URL(string: "http://localhost:\(port.port)") else { return }
        NSWorkspace.shared.open(url)
    }

    func purgeMemoryCache() async -> String {
        guard !isPurging else { return "Purge already in progress" }
        isPurging = true
        statusMessage = nil

        let result = await Task.detached(priority: .userInitiated) {
            Self.runCommand("/usr/bin/osascript", arguments: [
                "-e",
                "do shell script \"/usr/sbin/purge\" with administrator privileges"
            ])
        }.value

        isPurging = false
        refreshMemory()

        let message: String
        if result.status == 0 {
            message = "Memory cache purged"
        } else if result.stderr.localizedCaseInsensitiveContains("cancel") {
            message = "Purge cancelled"
        } else {
            message = "Purge failed"
        }
        statusMessage = message
        return message
    }

    func refreshNetworkStatus(force: Bool = true) {
        guard currentPathSatisfied else {
            networkProbeTask?.cancel()
            networkProbeTask = nil
            applyNetworkStatus(.offline, interface: .none)
            return
        }
        if !force,
           let lastProbe = lastNetworkProbeAt,
           Date().timeIntervalSince(lastProbe) < 10,
           network.status != .checking {
            return
        }
        if force {
            network = NetworkStatusSnapshot(status: .checking, interface: currentPathInterface)
        }
        probeInternetReachability(interface: currentPathInterface, debounceMs: 0)
    }

    // MARK: - Network Monitor & Lightweight Probe

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            let iface = Self.interfaceKind(for: path)
            Task { @MainActor [weak self] in
                self?.handlePathUpdate(satisfied: satisfied, interface: iface)
            }
        }
        pathMonitor = monitor
        monitor.start(queue: pathMonitorQueue)
    }

    private func handlePathUpdate(satisfied: Bool, interface: NetworkInterfaceKind) {
        currentPathSatisfied = satisfied
        currentPathInterface = interface

        guard !isDisplayAsleep else { return }

        guard satisfied else {
            networkProbeTask?.cancel()
            networkProbeTask = nil
            applyNetworkStatus(.offline, interface: .none)
            return
        }

        probeInternetReachability(interface: interface, debounceMs: 500)
    }

    private func probeInternetReachability(interface: NetworkInterfaceKind, debounceMs: Int) {
        networkProbeTask?.cancel()
        let deferNoInternetUntilRetry = lastSettledNetworkStatus == .offline
        networkProbeTask = Task { [weak self] in
            if debounceMs > 0 {
                try? await Task.sleep(for: .milliseconds(debounceMs))
                guard !Task.isCancelled else { return }
            }

            var attempt = 0
            while !Task.isCancelled {
                guard let self, self.currentPathSatisfied, !self.isDisplayAsleep else { return }

                let status: NetworkConnectionStatus
                if let primaryMs = await Self.probeEndpoint(NetworkLogic.probeURL, timeout: 4.0) {
                    status = NetworkLogic.classifyOnline(latencyMs: primaryMs)
                } else if !Task.isCancelled,
                          let fallbackMs = await Self.probeEndpoint(NetworkLogic.fallbackProbeURL, timeout: 3.5) {
                    status = NetworkLogic.classifyOnline(latencyMs: fallbackMs)
                } else {
                    status = .noInternet
                }

                guard !Task.isCancelled else { return }
                self.lastNetworkProbeAt = Date()

                if status != .noInternet {
                    self.networkProbeTask = nil
                    self.applyNetworkStatus(status, interface: interface)
                    return
                }

                if !(deferNoInternetUntilRetry && attempt == 0) {
                    self.applyNetworkStatus(.noInternet, interface: interface)
                }

                let delayMs = NetworkLogic.retryDelayMilliseconds(attempt: attempt)
                try? await Task.sleep(for: .milliseconds(delayMs))
                attempt += 1
            }
        }
    }

    private func applyNetworkStatus(_ status: NetworkConnectionStatus, interface: NetworkInterfaceKind) {
        let alert = NetworkLogic.alertForTransition(
            previous: lastSettledNetworkStatus,
            current: status,
            interface: interface
        )
        network = NetworkStatusSnapshot(status: status, interface: interface)
        if status != .checking {
            lastSettledNetworkStatus = status
            if status.isDisconnected != lastNotifiedNetworkDisconnected {
                lastNotifiedNetworkDisconnected = status.isDisconnected
                onStateChanged?()
            }
        }
        if let alert {
            onNetworkAlert?(alert)
        }
    }

    private nonisolated static func interfaceKind(for path: NWPath) -> NetworkInterfaceKind {
        guard path.status == .satisfied else { return .none }
        if path.usesInterfaceType(.wiredEthernet) {
            return .ethernet
        }
        if path.usesInterfaceType(.wifi) {
            return path.isExpensive ? .hotspot : .wifi
        }
        if path.usesInterfaceType(.cellular) {
            return .hotspot
        }
        return .other
    }

    private nonisolated static func probeEndpoint(_ url: URL, timeout: TimeInterval) async -> Int? {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: timeout
        )
        request.httpMethod = "HEAD"

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        let started = CFAbsoluteTimeGetCurrent()
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode < 500 else {
                return nil
            }
            let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000.0).rounded())
            return max(1, elapsedMs)
        } catch {
            return nil
        }
    }

    // MARK: - Kernel & Process Helpers

    private nonisolated static func readKernelMemorySnapshot() -> MemorySnapshot {
        let total = ProcessInfo.processInfo.physicalMemory
        let rawPageSize = sysconf(_SC_PAGESIZE)
        let pageSize = UInt64(max(4096, rawPageSize))

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let status: kern_return_t = withUnsafeMutablePointer(to: &stats) { statsPtr in
            statsPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard status == KERN_SUCCESS else { return .empty }

        let active = UInt64(stats.active_count) * pageSize
        let speculative = UInt64(stats.speculative_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let free = UInt64(stats.free_count) * pageSize

        let purgeable = UInt64(stats.purgeable_count) * pageSize
        let external = UInt64(stats.external_page_count) * pageSize
        let appRaw = active &+ speculative
        let reclaimable = purgeable &+ external
        let app = appRaw > reclaimable ? (appRaw - reclaimable) : active

        var swapUsage = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        sysctlbyname("vm.swapusage", &swapUsage, &swapSize, nil, 0)

        return MemorySnapshot(
            totalBytes: total,
            appBytes: app,
            wiredBytes: wired,
            compressedBytes: compressed,
            swapUsedBytes: swapUsage.xsu_used,
            freeBytes: free
        )
    }

    private nonisolated static func runCommand(_ executablePath: String, arguments: [String]) -> (status: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            var errData = Data()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.wait()
            process.waitUntilExit()
            return (
                process.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }
}
