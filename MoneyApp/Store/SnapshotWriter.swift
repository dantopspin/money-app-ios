import Foundation

/// Puts the saved file on disk away from the main actor.
///
/// Every change encoded the whole file and wrote it inline on the main actor:
/// each payment saved, each imported row, each tick of a dragged split. At a few
/// thousand payments that is a stall in the middle of whatever the person is
/// doing, and it grows with the length of their history.
///
/// Writes are serialised by the actor and carry a sequence number, because two
/// tasks awaiting the same actor may run in either order — without it an older
/// snapshot could land on top of a newer one.
actor SnapshotWriter {
    static let shared = SnapshotWriter()

    private var lastWritten = 0

    func write(_ snapshot: MoneySnapshot, sequence: Int) throws {
        // A newer state is already on disk; this one is history.
        guard sequence > lastWritten else { return }
        try snapshot.save()
        lastWritten = sequence
    }

    /// Tells the writer that the store wrote this sequence itself, so a queued
    /// older write doesn't overwrite it.
    func recordDirectWrite(sequence: Int) {
        lastWritten = max(lastWritten, sequence)
    }
}
