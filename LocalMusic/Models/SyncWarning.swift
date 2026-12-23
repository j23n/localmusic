import Foundation
import SyncKit

/// Something about sync that the person has to know or decide.
enum SyncWarning: Hashable, Identifiable, Sendable {
    /// The person deleted the app's data in iCloud's settings. Nothing goes up
    /// until they decide.
    case cloudCleared
    /// Someone else signed in to iCloud. Nothing syncs until the person
    /// decides, or the old account is back.
    case cloudAccountChanged
    /// Another device changed the recovery code, so a saved one is void.
    case recoveryCodeChanged
    /// The vault's devices removed each other, or changed the recovery code
    /// at once.
    case disputed
    /// Someone removed this device, but the device that did was removed too.
    /// No edits go out until the person decides.
    case held(device: String)
    /// Another device has to add this one again.
    case leftOut
    /// Another device set up a second vault at the same time.
    case otherVault(wins: Bool)
    /// A device that hasn't synced for a long time.
    case quiet(device: String)
    /// Another device wrote something that this version can't read.
    case needsNewerApp
    /// Playlists that devices made too big together.
    case tooLarge(count: Int)
    /// A playlist that was deleted, but that `device` changed before it knew,
    /// or a song that was deleted and that `device` added again. It stays.
    /// Several songs only when there are many.
    case returned([EntityID], names: [String], device: String)
    /// Synced objects that stay damaged.
    case damaged(count: Int)
    /// A device whose changes don't arrive.
    case behind(device: String)

    var id: Self { self }

    /// The ID of the device that it's about, if there is one.
    var device: String? {
        switch self {
        case .held(let device), .quiet(let device), .behind(let device), .returned(_, _, let device): device
        default: nil
        }
    }

    /// What to ask when a sync throws `error`, if it's about iCloud.
    init?(cloudChange error: any Error) {
        switch error {
        case is CloudDataCleared: self = .cloudCleared
        case is CloudAccountChanged: self = .cloudAccountChanged
        default: return nil
        }
    }

    /// How long trouble lasts before it's worth a warning. Until then the
    /// place it syncs through may just be slow.
    static let damagedAfter: TimeInterval = 3600
    static let behindAfter: TimeInterval = 2 * 86400

    /// - Parameter since: when each of the report's `rejected` objects and
    ///   `behind` devices first showed up (``updated(_:with:now:)``).
    static func all(in report: SyncReport, recoveryCodeChanged: Bool, since: [String: Date], now: Date) -> [SyncWarning] {
        func lasted(_ time: TimeInterval) -> (String) -> Bool {
            { now.timeIntervalSince(since[$0] ?? now) >= time }
        }
        var result: [SyncWarning] = []
        if recoveryCodeChanged { result.append(.recoveryCodeChanged) }
        if report.isKeyringDisputed { result.append(.disputed) }
        result += report.heldFor.sorted().map { .held(device: $0) }
        if report.isLeftOut { result.append(.leftOut) }
        if let other = report.otherVault { result.append(.otherVault(wins: other.wins)) }
        if report.needsNewerApp { result.append(.needsNewerApp) }
        if !report.tooLarge.isEmpty { result.append(.tooLarge(count: report.tooLarge.count)) }
        result += report.quietDevices.sorted().map { .quiet(device: $0) }
        let damaged = report.rejected.filter(lasted(damagedAfter)).count
        if damaged > 0 { result.append(.damaged(count: damaged)) }
        result += report.behind.union(report.waitingFor).filter(lasted(behindAfter)).sorted().map { .behind(device: $0) }
        return result
    }

    /// More songs than this from one device share a warning.
    static let mostReturnedSongs = 3

    /// A song or playlist that came back, and the device that changed it.
    struct Returned {
        let id: EntityID
        let name: String
        let device: String
    }

    static func ofReturned(_ items: [Returned]) -> [SyncWarning] {
        let sorted = items.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        var groups = sorted.filter { $0.id.kind == Playlist.kind }.map { [$0] }
        let songs = Dictionary(grouping: sorted.filter { $0.id.kind == Track.kind }, by: \.device)
        for (_, songs) in songs.sorted(by: { $0.key < $1.key }) {
            groups += songs.count > mostReturnedSongs ? [songs] : songs.map { [$0] }
        }
        return groups.map { .returned($0.map(\.id), names: $0.map(\.name), device: $0[0].device) }
    }

    /// `since` after another report: what's new starts now, and what's over
    /// is gone.
    static func updated(_ since: [String: Date], with report: SyncReport, now: Date) -> [String: Date] {
        let trouble = report.rejected.union(report.behind).union(report.waitingFor)
        return Dictionary(uniqueKeysWithValues: trouble.map { ($0, since[$0] ?? now) })
    }
}
