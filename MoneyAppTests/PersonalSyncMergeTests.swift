import Testing
@testable import MoneyApp

struct PersonalSyncMergeTests {
    @Test func independentChangesAndDeletes() {
        #expect(PersonalSyncMerge.resolve(base: 1, local: 1, remote: 2) == .merged(2))
        #expect(PersonalSyncMerge.resolve(base: 1, local: 2, remote: 1) == .merged(2))
        #expect(PersonalSyncMerge.resolve(base: 1, local: nil, remote: 1) == .merged(nil))
        #expect(PersonalSyncMerge.resolve(base: 1, local: 1, remote: nil) == .merged(nil))
        #expect(PersonalSyncMerge.resolve(base: 1, local: nil, remote: nil) == .merged(nil))
        #expect(PersonalSyncMerge.resolve(base: nil, local: 1, remote: nil) == .merged(1))
    }

    @Test func concurrentChangesNeverSilentlyOverwrite() {
        #expect(PersonalSyncMerge.resolve(base: 1, local: 2, remote: 3) == .conflict(local: 2, remote: 3))
        #expect(PersonalSyncMerge.resolve(base: 1, local: nil, remote: 2) == .conflict(local: nil, remote: 2))
        #expect(PersonalSyncMerge.resolve(base: nil, local: 2, remote: 3) == .conflict(local: 2, remote: 3))
    }

    @Test func exhaustiveSmallStateSpace() {
        let values: [Int?] = [nil, 0, 1, 2, 3]
        for base in values {
            for local in values {
                for remote in values {
                    let result = PersonalSyncMerge.resolve(base: base, local: local, remote: remote)
                    if local == remote { #expect(result == .merged(local)) }
                    else if local == base { #expect(result == .merged(remote)) }
                    else if remote == base { #expect(result == .merged(local)) }
                    else { #expect(result == .conflict(local: local, remote: remote)) }
                }
            }
        }
    }
}
