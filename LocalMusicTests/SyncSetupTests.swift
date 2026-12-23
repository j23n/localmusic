import Foundation
import SyncKit
import Testing
@testable import LocalMusic

/// The setup steps as the sheets run them, with two devices and one folder.
@MainActor
struct SyncSetupTests {

    @Test func start_needsTheCodeSaved() async throws {
        let folder = try TestFolder(), phone = try folder.vault()
        let setup = StartSetup(engine: phone.engine)
        await setup.start()
        #expect(!setup.isDone)
        setup.isSaved = true
        await setup.start()
        #expect(setup.isDone)
        #expect(await phone.engine.phase == .on)
    }

    @Test func start_saysWhenThereIsALibraryAlready() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        try await phone.engine.start(savedCode: RecoveryCode())
        let setup = StartSetup(engine: pad.engine)
        setup.isSaved = true
        await setup.start()
        #expect(!setup.isDone)
        #expect(setup.error == SyncMessage.text(for: SyncError.alreadySetUp))
    }

    @Test(arguments: [true, false])
    func join_keepsTheLibraryOnlyWhenAsked(keepsLibrary: Bool) async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        try await folder.addSong("Phone song", to: phone)
        try await folder.addSong("Pad song", to: pad)
        try await phone.engine.start(savedCode: RecoveryCode())

        let (offer, join) = try await pairUpToConfirming(new: pad, old: phone, keepsLibrary: keepsLibrary)
        await join.confirm()
        await offer.approve()
        #expect(offer.isDone)
        try await until { join.step == .joined }

        try await pad.engine.sync()
        let titles = try await pad.tracks().map(\.title).sorted()
        #expect(titles == (keepsLibrary ? ["Pad song", "Phone song"] : ["Phone song"]))
    }

    @Test func join_cancelledChangesNothing() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        try await folder.addSong("Pad song", to: pad)
        try await phone.engine.start(savedCode: RecoveryCode())

        let (offer, join) = try await pairUpToConfirming(new: pad, old: phone, keepsLibrary: false)
        await join.cancel()
        await offer.cancel()

        #expect(join.step == .enterCode)
        #expect(await pad.engine.phase == .off)
        #expect(try await pad.tracks().map(\.title) == ["Pad song"])
        #expect(await phone.engine.devices().count == 1)
    }

    @Test func join_refusesAMistypedCode() throws {
        let folder = try TestFolder(), setup = JoinSetup(engine: try folder.vault().engine, hasLibrary: false)
        setup.text = "ABCD"
        #expect(!setup.canContinue)
        setup.begin()
        #expect(setup.step == .enterCode)
    }

    @Test func offer_beginsAgainWithANewCode() async throws {
        let folder = try TestFolder(), phone = try folder.vault()
        try await phone.engine.start(savedCode: RecoveryCode())
        let setup = OfferSetup(engine: phone.engine, interval: .milliseconds(20))
        let shown = setup.code
        setup.begin()
        #expect(setup.code == shown)
        setup.begin()
        #expect(setup.code != shown)
        await setup.cancel()
    }

    @Test func recover_opensTheLibraryWithoutTheOtherDevice() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        try await folder.addSong("Phone song", to: phone)
        let code = RecoveryCode()
        try await phone.engine.start(savedCode: code)

        let setup = RecoverSetup(engine: pad.engine, hasLibrary: false)
        setup.text = RecoveryCode().text
        await setup.look()
        #expect(setup.sides.isEmpty)
        #expect(setup.error != nil)

        setup.text = code.text
        await setup.look()
        #expect(setup.candidates.map(\.name) == ["Phone"])
        await setup.recover()
        #expect(setup.report != nil)
        #expect(try await pad.tracks().map(\.title) == ["Phone song"])
        #expect(await pad.engine.devices().map(\.name) == ["Pad"])
    }

    @Test func recover_keepsTheDevicesChosen() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad")
        let code = RecoveryCode()
        try await phone.engine.start(savedCode: code)
        let setup = RecoverSetup(engine: pad.engine, hasLibrary: false)
        setup.text = code.text
        await setup.look()
        setup.keeping = Set(setup.candidates.map(\.id))
        await setup.recover()
        #expect(await Set(pad.engine.devices().map(\.name)) == ["Pad", "Phone"])
    }

    @Test func changeCode_replacesTheOldOne() async throws {
        let folder = try TestFolder(), phone = try folder.vault("Phone"), pad = try folder.vault("Pad"), old = RecoveryCode()
        try await phone.engine.start(savedCode: old)
        let setup = ChangeCodeSetup(engine: phone.engine)
        setup.isSaved = true
        setup.text = RecoveryCode().text
        await setup.change()
        #expect(setup.error == SyncMessage.text(for: SyncError.wrongCode))

        setup.text = old.text
        await setup.change()
        #expect(setup.isDone)
        #expect(try await pad.engine.keyringSides(with: old).isEmpty)
        #expect(try await pad.engine.keyringSides(with: setup.newCode).count == 1)
    }

    // MARK: - Helpers

    /// Runs pairing until both devices show their numbers.
    private func pairUpToConfirming(new: MusicVault, old: MusicVault, keepsLibrary: Bool) async throws -> (OfferSetup, JoinSetup) {
        let offer = OfferSetup(engine: old.engine, interval: .milliseconds(20))
        let join = JoinSetup(engine: new.engine, hasLibrary: true, interval: .milliseconds(20))
        offer.begin()
        join.text = offer.code.text
        join.keepsLibrary = keepsLibrary
        join.begin()
        try await until { offer.request != nil }
        let request = try #require(offer.request)
        #expect(request.name == "Pad")
        try await until { join.step == .confirm(request.confirmation) }
        return (offer, join)
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(condition())
    }
}
