import Foundation
import SyncKit
import Testing
@testable import LocalMusic

struct SyncWarningTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func quietReport_warnsOfNothing() {
        #expect(SyncWarning.all(in: SyncReport(), recoveryCodeChanged: false, since: [:], now: now).isEmpty)
    }

    @Test func decisions_showAtOnce() {
        var report = SyncReport()
        report.isKeyringDisputed = true
        report.isLeftOut = true
        report.heldFor = ["b", "a"]
        let warnings = SyncWarning.all(in: report, recoveryCodeChanged: true, since: [:], now: now)
        #expect(warnings == [.recoveryCodeChanged, .disputed, .held(device: "a"), .held(device: "b"), .leftOut])
    }

    @Test func whatOnlyThePersonCanFix_showsAtOnce() throws {
        var report = SyncReport()
        report.tooLarge = [try #require(EntityID.random(kind: "playlist"))]
        #expect(SyncWarning.all(in: report, recoveryCodeChanged: false, since: [:], now: now) == [.tooLarge(count: 1)])
    }

    @Test func manyReturnedSongs_shareAWarning() throws {
        func item(_ kind: String, _ name: String, _ device: String) throws -> SyncWarning.Returned {
            SyncWarning.Returned(id: try #require(EntityID(kind: kind, name: name.lowercased())), name: name, device: device)
        }
        func names(_ warnings: [SyncWarning]) -> [[String]] {
            warnings.compactMap { if case .returned(_, let names, _) = $0 { names } else { nil } }
        }
        let few = try [item("track", "B", "pad"), item("track", "A", "pad"), item("playlist", "Mix", "pad")]
        #expect(names(SyncWarning.ofReturned(few)) == [["Mix"], ["A"], ["B"]])
        let many = try few + [item("track", "D", "pad"), item("track", "C", "pad"), item("track", "E", "mac")]
        #expect(names(SyncWarning.ofReturned(many)) == [["Mix"], ["E"], ["A", "B", "C", "D"]])
        let warning = try #require(SyncWarning.ofReturned(many).last)
        #expect(SyncMessage.text(for: warning, device: "Pad") == "“A” and 3 more songs were deleted, but “Pad” added them again.")
    }

    @Test func trouble_showsOnlyWhenItLasts() {
        var report = SyncReport()
        report.rejected = ["log/a/1/x"]
        report.behind = ["b"]
        let since = SyncWarning.updated([:], with: report, now: now)
        func warnings(after seconds: TimeInterval) -> [SyncWarning] {
            SyncWarning.all(in: report, recoveryCodeChanged: false, since: SyncWarning.updated(since, with: report, now: now + seconds), now: now + seconds)
        }
        #expect(warnings(after: 60).isEmpty)
        #expect(warnings(after: SyncWarning.damagedAfter) == [.damaged(count: 1)])
        #expect(warnings(after: SyncWarning.behindAfter) == [.damaged(count: 1), .behind(device: "b")])
    }

    @Test func updated_forgetsWhatIsOver() {
        #expect(SyncWarning.updated(["b": now], with: SyncReport(), now: now).isEmpty)
    }
}
