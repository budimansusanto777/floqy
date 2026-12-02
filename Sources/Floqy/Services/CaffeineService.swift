// Copyright (C) 2026 budimansusanto777
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import IOKit.pwr_mgt

/// Prevents macOS idle display sleep using native IOKit power assertions with optional timed expiry.
@MainActor
final class CaffeineService: ObservableObject {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var activeDuration: CaffeineDuration = .hours1
    @Published private(set) var endsAt: Date?
    @Published private(set) var remainingSeconds: Int?

    var onStateChanged: (() -> Void)?
    var onExpired: (() -> Void)?

    var badgeText: String {
        CaffeineLogic.compactBadgeText(
            isActive: isActive,
            duration: activeDuration,
            remainingSeconds: remainingSeconds
        )
    }

    nonisolated(unsafe) private var assertionID: IOPMAssertionID = 0
    nonisolated(unsafe) private var hasAssertion: Bool = false
    private var timerTask: Task<Void, Never>?

    deinit {
        if hasAssertion {
            IOPMAssertionRelease(assertionID)
        }
    }

    @discardableResult
    func activate(duration: CaffeineDuration) -> Bool {
        if !hasAssertion {
            var newID: IOPMAssertionID = 0
            let status = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Floqy Keep Awake" as CFString,
                &newID
            )
            guard status == kIOReturnSuccess else {
                return false
            }
            assertionID = newID
            hasAssertion = true
        }

        timerTask?.cancel()
        timerTask = nil

        isActive = true
        activeDuration = duration

        if let secs = duration.seconds {
            let deadline = Date().addingTimeInterval(TimeInterval(secs))
            endsAt = deadline
            remainingSeconds = secs
            timerTask = Task { [weak self] in
                while !Task.isCancelled {
                    let intervalSeconds: UInt64 = (self?.remainingSeconds ?? 0) <= 60 ? 1 : 10
                    try? await Task.sleep(for: .seconds(intervalSeconds))
                    guard !Task.isCancelled, let self else { break }
                    let now = Date()
                    if CaffeineLogic.isExpired(endsAt: deadline, now: now) {
                        self.deactivate(expired: true)
                        break
                    }
                    self.remainingSeconds = CaffeineLogic.remainingSeconds(endsAt: deadline, now: now)
                }
            }
        } else {
            endsAt = nil
            remainingSeconds = nil
        }

        onStateChanged?()
        return true
    }

    func deactivate(expired: Bool = false) {
        timerTask?.cancel()
        timerTask = nil

        if hasAssertion {
            IOPMAssertionRelease(assertionID)
            hasAssertion = false
            assertionID = 0
        }

        if isActive || endsAt != nil || remainingSeconds != nil {
            isActive = false
            endsAt = nil
            remainingSeconds = nil
            onStateChanged?()
            if expired {
                onExpired?()
            }
        }
    }

    func stop() {
        deactivate(expired: false)
    }
}
