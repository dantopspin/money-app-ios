import Foundation

/// One serialization boundary for queued writes, synchronous lifecycle flushes
/// and deletion. Encoding stays off the main actor for ordinary writes.
/// The lock also covers the physical write: sequence checks alone cannot stop
/// an older write that was already in flight when a direct flush began.
final class SnapshotWriter: @unchecked Sendable {
    static let shared = SnapshotWriter()
    private let lock = NSLock()
    private var lastWritten = 0

    func write(_ snapshot: MoneySnapshot, sequence: Int) throws {
        try lock.withLock {
            guard sequence > lastWritten else { return }
            try snapshot.save()
            lastWritten = sequence
        }
    }

    func delete(sequence: Int) throws {
        try lock.withLock {
            // Invalidate queued writes even if deletion partly fails.
            lastWritten = max(lastWritten, sequence)
            try MoneySnapshot.deleteSaved()
        }
    }
}
