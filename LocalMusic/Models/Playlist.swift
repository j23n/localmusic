import Foundation
import SyncKit

/// A playlist. The same song can be in it more than once, so each place has
/// an ID of its own.
struct Playlist: Identifiable, Hashable, Sendable {
    static let kind = "playlist"

    struct Entry: Identifiable, Hashable, Sendable {
        let id: String
        let track: EntityID
        /// Entries are in the order of their positions. A move changes only
        /// the positions of what moved, so moves on two devices both count.
        var position: Double

        init(id: String = UUID().uuidString.lowercased(), track: EntityID, position: Double) {
            self.id = id
            self.track = track
            self.position = position
        }
    }

    let id: EntityID
    var name: String
    private(set) var entries: [Entry]

    init(id: EntityID, name: String, entries: [Entry] = []) {
        self.id = id
        self.name = name
        self.entries = Self.sorted(entries)
    }

    /// New entries for `tracks`, after the last one.
    func newEntries(for tracks: [EntityID]) -> [Entry] {
        let last = entries.last?.position ?? 0
        return tracks.enumerated().map { Entry(track: $1, position: last + Double($0 + 1)) }
    }

    /// The positions to change so that the entries at `offsets` come before
    /// the one at `destination`, as `onMove` gives them, by entry ID.
    func positions(moving offsets: IndexSet, to destination: Int) -> [String: Double] {
        let moved = offsets.map { entries[$0] }
        guard !moved.isEmpty else { return [:] }
        let before = entries.indices.filter { $0 < destination && !offsets.contains($0) }.map { entries[$0] }
        let after = entries.indices.filter { $0 >= destination && !offsets.contains($0) }.map { entries[$0] }

        let count = Double(moved.count + 1)
        let lower = before.last?.position ?? after.first.map { $0.position - count } ?? 0
        let upper = after.first?.position ?? lower + count
        let new = moved.indices.map { lower + (upper - lower) * Double($0 + 1) / count }
        let isBetween = zip([lower] + new, new + [upper]).allSatisfy { $0 < $1 }
        if isBetween {
            return Dictionary(uniqueKeysWithValues: zip(moved.map(\.id), new))
        }
        // No numbers are left between the neighbors, so number all of them.
        return Dictionary(uniqueKeysWithValues: (before + moved + after).enumerated().map { ($1.id, Double($0 + 1)) })
    }

    mutating func add(_ new: [Entry]) {
        entries = Self.sorted(entries + new)
    }

    mutating func remove(_ ids: Set<String>) {
        entries.removeAll { ids.contains($0.id) }
    }

    mutating func setPositions(_ positions: [String: Double]) {
        entries = Self.sorted(entries.map { entry in
            var entry = entry
            entry.position = positions[entry.id] ?? entry.position
            return entry
        })
    }

    /// Two devices may give two entries the same position, so the ID decides
    /// between them.
    private static func sorted(_ entries: [Entry]) -> [Entry] {
        entries.sorted { ($0.position, $0.id) < ($1.position, $1.id) }
    }
}
