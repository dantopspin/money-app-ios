import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct AppLockTests {
    @Test func preferenceChangesOnlyAfterAuthentication() async {
        let name = "AppLockTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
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
        #expect(await lock.unlock())
        #expect(await lock.setEnabled(false))
        #expect(!defaults.bool(forKey: AppLock.storageKey))
    }

    @Test func coldLaunchAndFailedUnlockRemainLocked() async {
        let name = "AppLockTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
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
        defaults.set(true, forKey: AppLock.storageKey)
        var continuation: CheckedContinuation<Bool, Never>?
        let lock = AppLock(defaults: defaults, authenticate: {
            await withCheckedContinuation { continuation = $0 }
        })
        let task = Task { await lock.unlock() }
        while continuation == nil { await Task.yield() }
        lock.background()
        continuation?.resume(returning: true)
        #expect(!(await task.value))
        #expect(lock.isLocked)
    }
}
