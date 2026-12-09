import Foundation
import LocalAuthentication
import Observation

/// A local UI gate, not encryption or an account. Only successful device-owner
/// authentication changes the persisted preference.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()
    static let storageKey = "appLockEnabled"

    enum Phase: Equatable {
        case disabled, unlocked, locked, enabling, disabling, unlocking
    }

    private(set) var phase: Phase
    var isEnabled: Bool {
        switch phase {
        case .disabled, .enabling: false
        default: true
        }
    }
    var isLocked: Bool { phase == .locked || phase == .unlocking }
    var isBusy: Bool { phase == .enabling || phase == .disabling || phase == .unlocking }
    private(set) var autoAttempted = false
    private(set) var isForeground = true
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var context: LAContext?
    @ObservationIgnored private let authenticateOverride: (@MainActor () async -> Bool)?

    init(defaults: UserDefaults = .standard, authenticate: (@MainActor () async -> Bool)? = nil) {
        self.defaults = defaults
        authenticateOverride = authenticate
        phase = defaults.bool(forKey: Self.storageKey) ? .locked : .disabled
    }

    func foreground() {
        isForeground = true
    }

    func background() {
        isForeground = false
        generation += 1
        context?.invalidate()
        context = nil
        autoAttempted = false
        phase = defaults.bool(forKey: Self.storageKey) ? .locked : .disabled
    }

    func automaticUnlock() async {
        guard isForeground, phase == .locked, !autoAttempted else { return }
        autoAttempted = true
        _ = await unlock()
    }

    @discardableResult
    func unlock() async -> Bool {
        guard isForeground, phase == .locked else { return false }
        autoAttempted = true
        return await perform(pending: .unlocking, success: .unlocked, failure: .locked)
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        guard isForeground else { return false }
        if enabled, phase == .disabled {
            return await perform(pending: .enabling, success: .unlocked, failure: .disabled)
        }
        if !enabled, phase == .unlocked {
            return await perform(pending: .disabling, success: .disabled, failure: .unlocked)
        }
        return false
    }

    private func perform(pending: Phase, success: Phase, failure: Phase) async -> Bool {
        generation += 1
        let ticket = generation
        phase = pending
        let accepted: Bool
        if let authenticateOverride {
            accepted = await authenticateOverride()
        } else {
            let request = LAContext()
            context = request
            var error: NSError?
            if request.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
                accepted = (try? await request.evaluatePolicy(
                    .deviceOwnerAuthentication,
                    localizedReason: String(localized: "Authenticate to protect your finances.")
                )) == true
            } else {
                accepted = false
            }
        }
        guard ticket == generation, isForeground else { return false }
        context = nil
        phase = accepted ? success : failure
        if accepted, pending == .enabling || pending == .disabling {
            defaults.set(pending == .enabling, forKey: Self.storageKey)
        }
        return accepted
    }
}
