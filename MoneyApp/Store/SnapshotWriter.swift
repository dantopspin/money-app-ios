import Foundation
import os

/// Puts the saved file on disk away from the main actor, while coordinating
/// with synchronous background flushes so an older snapshot can never overwrite
/// a newer one.
actor SnapshotWriter {
    static let shared = SnapshotWriter()

    private static let writeLock = OSAllocatedUnfairLock(initialState: 0)

    func write(_ snapshot: MoneySnapshot, sequence: Int) throws {
        let isStale = Self.writeLock.withLock { sequence <= $0 }
        guard !isStale else { return }
        let data = try JSONEncoder().encode(snapshot)
        try Self.commit(data, sequence: sequence)
    }

    /// Synchronous write path for app backgrounding, serialized against in-flight
    /// background actor writes via `writeLock`.
    nonisolated static func writeImmediately(_ snapshot: MoneySnapshot, sequence: Int) throws {
        let data = try JSONEncoder().encode(snapshot)
        try commit(data, sequence: sequence)
    }

    private static func commit(_ data: Data, sequence: Int) throws {
        try writeLock.withLock { lastWritten in
            guard sequence > lastWritten else { return }
            // Reserve the sequence even when the write fails; an older write
            // must not become eligible after a newer failed attempt.
            lastWritten = sequence
            try MoneySnapshot.writeEncoded(data)
        }
    }

    /// Deletion shares the same physical-write lock and invalidates all older work.
    nonisolated static func deleteImmediately(sequence: Int) throws {
        try writeLock.withLock { lastWritten in
            lastWritten = max(lastWritten, sequence)
            try MoneySnapshot.deleteSaved()
        }
    }

    func recordDirectWrite(sequence: Int) {
        Self.writeLock.withLock { lastWritten in
            lastWritten = max(lastWritten, sequence)
        }
    }
}
