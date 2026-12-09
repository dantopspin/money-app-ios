import Foundation
import LocalAuthentication
import Testing
@testable import MoneyApp

@MainActor
struct AppLockTests {
    @Test func preferenceChangesOnlyAfterAuthentication() async {
        let name = "AppLockTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "hasFinishedOnboarding")
        let denied = AppLock(defaults: defaults, authenticate: { false })
        #expect(!(await denied.setEnabled(true)))
        #expect(denied.phase == .disabled)
        #expect(!defaults.bool(forKey: AppLock.storageKey))
        let lock = AppLock(defaults: defaults, authenticate: { true })
        #expect(await lock.setEnabled(true))
        #expect(lock.phase == .unlocked)
        #expect(defaults.bool(forKey: AppLock.storageKey))
        lock.background()
        #expect(lock.isLocked)
        #expect(!(await lock.setEnabled(false)))
        #expect(!(await lock.unlock()))
        lock.foreground()
        #expect(await lock.unlock())
        #expect(await lock.setEnabled(false))
        #expect(!defaults.bool(forKey: AppLock.storageKey))
    }

    @Test func coldLaunchAndFailedUnlockRemainLocked() async {
        let name = "AppLockTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "hasFinishedOnboarding")
        defaults.set(true, forKey: AppLock.storageKey)
        let lock = AppLock(defaults: defaults, authenticate: { false })
        #expect(lock.isLocked)
        await lock.automaticUnlock()
        #expect(lock.isLocked)
        #expect(lock.autoAttempted)
        lock.background()
        #expect(!lock.autoAttempted)
    }

    @Test func backgroundInvalidatesAnInFlightAuthentication() async {
        let name = "AppLockTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "hasFinishedOnboarding")
        defaults.set(true, forKey: AppLock.storageKey)
        var continuation: CheckedContinuation<Bool, Never>?
        let lock = AppLock(defaults: defaults, authenticate: {
            await withCheckedContinuation { continuation = $0 }
        })
        let task = Task { await lock.unlock() }
        for _ in 0..<1_000 {
            if continuation != nil { break }
            await Task.yield()
        }
        guard let pending = continuation else {
            task.cancel()
            Issue.record("Authentication did not start")
            return
        }
        lock.background()
        pending.resume(returning: true)
        #expect(!(await task.value))
        #expect(lock.isLocked)
    }
}

extension AppLockTests {
    @Test func repeatedLifecycleAndAuthenticationStress() async {
        let name = "AppLockStress." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "hasFinishedOnboarding")
        var accepted = true
        var attempts = 0
        let lock = AppLock(defaults: defaults, authenticate: {
            attempts += 1
            return accepted
        })
        #expect(await lock.setEnabled(true))
        for cycle in 0..<500 {
            lock.background()
            lock.background()
            #expect(lock.isLocked)
            let before = attempts
            #expect(!(await lock.unlock()))
            await lock.automaticUnlock()
            #expect(attempts == before)
            lock.foreground()
            accepted = cycle.isMultiple(of: 2)
            await lock.automaticUnlock()
            await lock.automaticUnlock()
            #expect(attempts == before + 1)
            #expect(lock.isLocked == !accepted)
            if !accepted {
                accepted = true
                #expect(await lock.unlock())
            }
            #expect(lock.phase == .unlocked)
            #expect(defaults.bool(forKey: AppLock.storageKey))
        }
        accepted = false
        #expect(!(await lock.setEnabled(false)))
        #expect(lock.isEnabled)
        accepted = true
        #expect(await lock.setEnabled(false))
        #expect(!lock.isEnabled)
    }

    @Test func manualAttemptDoesNotTriggerAutomaticRetry() async {
        let name = "AppLockManual." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "hasFinishedOnboarding")
        defaults.set(true, forKey: AppLock.storageKey)
        var attempts = 0
        let lock = AppLock(defaults: defaults, authenticate: {
            attempts += 1
            return false
        })
        #expect(!(await lock.unlock()))
        await lock.automaticUnlock()
        #expect(attempts == 1)
        #expect(lock.isLocked)
    }
}

extension AppLockTests {
    @Test func preOnboardingNeverLocks() async {
        let name = "AppLockOnboarding." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: AppLock.storageKey)
        let lock = AppLock(defaults: defaults, authenticate: { true })
        #expect(!lock.isLocked)
        #expect(!(await lock.setEnabled(true)))
        lock.background()
        lock.foreground()
        #expect(!lock.isLocked)
        lock.updateOnboarding(true)
        #expect(lock.isLocked)
    }

    @Test func eraseFailurePreservesLockAndSuccessResets() throws {
        let name = "AppLockErase." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "hasFinishedOnboarding")
        defaults.set(true, forKey: AppLock.storageKey)
        let lock = AppLock(defaults: defaults, authenticate: { false })
        let snapshot = MoneySnapshot.empty(currencyCode: "GBP", now: .now, calendar: .current)
        let writer = SnapshotWriter(save: { _ in }, remove: { throw CocoaError(.fileWriteNoPermission) })
        let failing = MoneyStore(snapshot: snapshot, writer: writer)
        do {
            try failing.deleteAll(resetOnboarding: false, appLock: lock)
            Issue.record("Erase unexpectedly succeeded")
        } catch {}
        #expect(lock.isLocked)
        #expect(defaults.bool(forKey: AppLock.storageKey))
        let succeeding = MoneyStore(snapshot: snapshot, writer: SnapshotWriter(save: { _ in }, remove: {}))
        try succeeding.deleteAll(resetOnboarding: false, appLock: lock)
        #expect(lock.phase == .disabled)
        #expect(!defaults.bool(forKey: AppLock.storageKey))
        #expect(!lock.autoAttempted)
    }

    @Test func deferredRouteReplaysOnceAfterUnlock() {
        let router = AppRouter()
        router.receive(.add, isReady: true, locked: true)
        router.receive(.settings, isReady: true, locked: true)
        router.clearForLock()
        #expect(router.sheet == nil)
        #expect(router.todayDestination == nil)
        router.replayDeferred(isReady: true, locked: true)
        #expect(router.deferredRoute == .settings)
        router.replayDeferred(isReady: true, locked: false)
        #expect(router.todayDestination == .settings)
        #expect(router.deferredRoute == nil)
        router.resetForOnboarding()
        router.replayDeferred(isReady: true, locked: false)
        #expect(router.todayDestination == nil)
    }

    @Test func typedAuthenticationFailures() {
        #expect(AppLock.Failure.map(NSError(domain: LAError.errorDomain, code: LAError.Code.userCancel.rawValue)) == .userCancel)
        #expect(AppLock.Failure.map(NSError(domain: LAError.errorDomain, code: LAError.Code.biometryLockout.rawValue)) == .biometryLockout)
        #expect(AppLock.Failure.map(NSError(domain: LAError.errorDomain, code: LAError.Code.passcodeNotSet.rawValue)) == .passcodeNotSet)
        #expect(AppLock.Failure.map(NSError(domain: LAError.errorDomain, code: LAError.Code.systemCancel.rawValue)) == .systemCancel)
        #expect(AppLock.Failure.map(nil) == .other)
    }
}
