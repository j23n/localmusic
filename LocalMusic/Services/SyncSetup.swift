import Foundation
import Observation
import SyncKit

// The steps to turn on sync, add a device and use the recovery code, without
// any views. Each type is made when its sheet opens, and `cancel()` is called
// when the person leaves it.

// MARK: - Turning sync on

/// Turns on sync on the first device.
@Observable
@MainActor
final class StartSetup {
    /// Show it, and call `start()` once the person has saved it.
    let code = RecoveryCode()
    var isSaved = false
    private(set) var isWorking = false
    private(set) var isDone = false
    var error: String?

    @ObservationIgnored private let engine: SyncEngine

    init(engine: SyncEngine) { self.engine = engine }

    var canStart: Bool { isSaved && !isWorking }

    func start() async {
        guard canStart else { return }
        isWorking = true
        defer { isWorking = false }
        Log.sync.info("Turning on sync")
        do { try await engine.start(savedCode: code) } catch {
            // When only the first sync failed, sync is on, and goes on later.
            guard await engine.phase == .on else {
                self.error = SyncMessage.text(for: error)
                return
            }
            Log.sync.warning("Sync is on, but its first sync failed: \(error)")
        }
        isDone = true
    }
}

// MARK: - Adding a device, on the new one

/// Adds this device to a synced library, with the code another one shows.
@Observable
@MainActor
final class JoinSetup {
    enum Step: Equatable {
        case enterCode
        /// Looking for the other device.
        case looking
        /// Ask whether the other device shows the same number, then call
        /// `confirm()` or `cancel()`.
        case confirm(String)
        /// The person has to confirm it on the other device, too.
        case waitingForApproval
        case joined
    }

    var text = ""
    /// Whether the songs and playlists on this device go into the synced
    /// library. Otherwise joining deletes them.
    var keepsLibrary = true
    /// Whether there is anything on this device to ask that about.
    let hasLibrary: Bool
    private(set) var step = Step.enterCode
    var error: String?

    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private var code: PairingCode?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// - Parameter interval: how often to look for the other device's answer.
    init(engine: SyncEngine, hasLibrary: Bool, interval: Duration = .seconds(3)) {
        self.engine = engine
        self.hasLibrary = hasLibrary
        self.interval = interval
    }

    private var typedCode: PairingCode? { PairingCode(text, app: MusicVault.app.id) }

    var canContinue: Bool { step == .enterCode && typedCode != nil }

    func begin() {
        guard step == .enterCode, let code = typedCode else { return }
        self.code = code
        step = .looking
        task = Task { [weak self] in await self?.join(with: code) }
    }

    func confirm() async {
        guard case .confirm = step, let code else { return }
        step = .waitingForApproval
        do { try await engine.confirmJoining(with: code) } catch { fail(error) }
    }

    func cancel() async {
        guard step != .joined else { return }
        task?.cancel()
        await engine.cancelJoining()
        step = .enterCode
    }

    private func fail(_ error: any Error) {
        task?.cancel()
        step = .enterCode
        self.error = SyncMessage.text(for: error)
    }

    private func join(with code: PairingCode) async {
        var hasRequested = false
        while !Task.isCancelled {
            do {
                if !hasRequested {
                    try await engine.requestToJoin(with: code, keepingEdits: !hasLibrary || keepsLibrary)
                    hasRequested = true
                }
                let progress = try await engine.continueJoining(with: code)
                guard !Task.isCancelled else { return }
                switch progress {
                case .waiting: break
                // The person may have confirmed it while this ran.
                case .confirm(let number): if step != .waitingForApproval { step = .confirm(number) }
                case .waitingForApproval: step = .waitingForApproval
                case .joined:
                    step = .joined
                    return
                }
            } catch ObjectStoreError.unavailable(let reason) {
                Log.sync.warning("Pairing waits for the sync folder: \(reason)")
            } catch {
                if !Task.isCancelled { fail(error) }
                return
            }
            try? await Task.sleep(for: interval)
        }
    }
}

// MARK: - Adding a device, on one that syncs

/// Shows a code for a new device, and adds the device.
@Observable
@MainActor
final class OfferSetup {
    private(set) var code = PairingCode(app: MusicVault.app.id)
    /// The new device, once it has the code. Ask whether it shows the same
    /// number, then call `approve()` or `cancel()`.
    private(set) var request: JoinRequest?
    private(set) var isWorking = false
    private(set) var isDone = false
    var error: String?

    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let interval: Duration
    /// The code that `begin()` last made count.
    @ObservationIgnored private var offeredCode: PairingCode?
    @ObservationIgnored private var offeredAt = Date()
    @ObservationIgnored private var task: Task<Void, Never>?

    /// - Parameter interval: how often to look for the new device.
    init(engine: SyncEngine, interval: Duration = .seconds(3)) {
        self.engine = engine
        self.interval = interval
    }

    /// Makes `code` count. Also after an error, with a new code, because one
    /// that failed counts no more.
    func begin() {
        task?.cancel()
        if offeredCode == code { code = PairingCode(app: MusicVault.app.id) }
        offeredCode = code
        request = nil
        offeredAt = Date()
        task = Task { [weak self, code, offeredAt] in await self?.wait(for: code, offeredAt) }
    }

    private func wait(for code: PairingCode, _ offeredAt: Date) async {
        while !Task.isCancelled {
            do {
                if let request = try await engine.joinRequest(for: code, offeredAt: offeredAt) {
                    if !Task.isCancelled { self.request = request }
                    return
                }
            } catch ObjectStoreError.unavailable(let reason) {
                Log.sync.warning("Pairing waits for the sync folder: \(reason)")
            } catch {
                guard !Task.isCancelled else { return }
                begin()
                self.error = SyncMessage.text(for: error)
                return
            }
            try? await Task.sleep(for: interval)
        }
    }

    func approve() async {
        guard let request, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await engine.approve(request, for: code, offeredAt: offeredAt)
            isDone = true
        } catch {
            // Without a connection, the person can approve the same device
            // again.
            if !(error is ObjectStoreError) { begin() }
            self.error = SyncMessage.text(for: error)
        }
    }

    func cancel() async {
        guard !isDone else { return }
        task?.cancel()
        try? await engine.cancelOffer(code)
    }
}

// MARK: - Recovering

/// Opens the synced library with the recovery code: when the other devices are
/// lost, or when they removed each other.
@Observable
@MainActor
final class RecoverSetup {
    var text = ""
    /// The lists of devices to choose from, once the code was right. More than
    /// one when devices removed each other.
    private(set) var sides: [KeyringSide] = []
    /// The ID of the chosen list.
    var side: String? { didSet { if side != oldValue { keeping = [] } } }
    /// The devices the person still has. The others are removed.
    var keeping: Set<String> = []
    /// As in `JoinSetup`.
    var keepsLibrary = true
    let hasLibrary: Bool
    /// The sync folder lacks some of what the devices wrote. Ask whether to
    /// go on without it, with `recover(acceptingLosses: true)`.
    var isIncomplete = false
    private(set) var isWorking = false
    /// What the recovery brought, once it's done.
    private(set) var report: SyncReport?
    var error: String?

    @ObservationIgnored private let engine: SyncEngine

    init(engine: SyncEngine, hasLibrary: Bool) {
        self.engine = engine
        self.hasLibrary = hasLibrary
    }

    private var code: RecoveryCode? { RecoveryCode(text) }

    var canLook: Bool { code != nil && sides.isEmpty && !isWorking }

    var chosenSide: KeyringSide? { sides.first { $0.id == side } }

    /// The devices that can stay.
    var candidates: [SyncDevice] {
        guard let chosenSide else { return [] }
        return chosenSide.devices.filter { chosenSide.onEverySide.contains($0.id) && !$0.isThisDevice }
    }

    /// Checks the code and looks up the devices.
    func look() async {
        guard canLook, let code else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            sides = try await engine.keyringSides(with: code)
            guard !sides.isEmpty else { throw SyncError.wrongCode }
            if sides.count == 1 { side = sides.first?.id }
        } catch {
            self.error = SyncMessage.text(for: error)
        }
    }

    func recover(acceptingLosses: Bool = false) async {
        guard let code, let chosenSide, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            report = try await engine.recover(
                with: code, keeping: keeping, keepingEdits: !hasLibrary || keepsLibrary,
                side: sides.count > 1 ? chosenSide.id : nil, acceptingLosses: acceptingLosses
            )
        } catch SyncError.incomplete {
            isIncomplete = true
        } catch {
            self.error = SyncMessage.text(for: error)
        }
    }
}

/// Replaces the recovery code.
@Observable
@MainActor
final class ChangeCodeSetup {
    /// The current code, as typed.
    var text = ""
    let newCode = RecoveryCode()
    var isSaved = false
    private(set) var isWorking = false
    private(set) var isDone = false
    var error: String?

    @ObservationIgnored private let engine: SyncEngine

    init(engine: SyncEngine) { self.engine = engine }

    var canChange: Bool { RecoveryCode(text) != nil && isSaved && !isWorking }

    func change() async {
        guard canChange, let current = RecoveryCode(text) else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await engine.changeRecoveryCode(from: current, to: newCode)
            isDone = true
        } catch SyncError.wrongCode {
            error = SyncMessage.text(for: SyncError.wrongCode)
        } catch {
            // The new code may count already.
            self.error = SyncMessage.text(for: error) + " Keep both codes, and try again."
        }
    }
}
