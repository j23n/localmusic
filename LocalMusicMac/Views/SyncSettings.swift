import SwiftUI
import SyncKit

struct SyncSettings: View {
    @Environment(SyncStore.self) private var sync
    @Environment(LibraryStore.self) private var library

    private enum Sheet: Identifiable {
        case start, join, recover, addDevice, changeCode
        var id: Self { self }
    }

    @State private var sheet: Sheet?
    @State private var removing: SyncDevice?
    @State private var error: String?

    private var hasLibrary: Bool { !library.tracks.isEmpty || !library.playlists.isEmpty }

    var body: some View {
        Form {
            if !sync.warnings.isEmpty { warnings }
            switch sync.phase {
            case .off: setUp
            case .removed: removed
            case .catchingUp, .on:
                status
                devices
            }
        }
        .disabled(library.status != .ready)
        .task { await sync.refresh() }
        .sheet(item: $sheet) { sheet in
            if let engine = sync.engine {
                switch sheet {
                case .start: StartSyncSheet(engine: engine)
                case .join: JoinSheet(engine: engine, hasLibrary: hasLibrary)
                case .recover: RecoverSheet(engine: engine, hasLibrary: hasLibrary && sync.phase == .off)
                case .addDevice: AddDeviceSheet(engine: engine)
                case .changeCode: ChangeCodeSheet(engine: engine)
                }
            }
        }
        .confirmationDialog("Remove “\(removing?.name ?? "")”?", isPresented: $removing.isSet(), presenting: removing) { device in
            Button("Remove Device", role: .destructive) { run { try await sync.remove(device.id) } }
        } message: { _ in
            Text("It keeps the songs it has, but gets nothing new.")
        }
        .problemAlert($error)
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() } catch { self.error = SyncMessage.text(for: error) }
        }
    }

    // MARK: - Sections

    private var setUp: some View {
        Section {
            SyncFolderRow()
            SettingRow(title: "First device", detail: "Starts a synced library with the songs on this Mac.") {
                Button("Turn On Sync…") { sheet = .start }
            }
            SettingRow(title: "Another device already syncs", detail: "Adds this Mac to its library.") {
                Button("Join…") { sheet = .join }
            }
            SettingRow(title: "Lost all your devices", detail: "Opens your library with the recovery code.") {
                Button("Recover…") { sheet = .recover }
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Your library is only on this Mac. Choose a folder that all your devices can reach, such as one in iCloud Drive or one that Syncthing keeps in step. Everything in it is end-to-end encrypted.")
        }
    }

    private var removed: some View {
        Section {
            SyncFolderRow()
            SettingRow(title: "Add this Mac again", detail: "With a code from one of your other devices.") {
                Button("Join…") { sheet = .join }
            }
            SettingRow(title: "Lost all your devices", detail: "Opens your library with the recovery code.") {
                Button("Recover…") { sheet = .recover }
            }
        } header: {
            Text("This Mac was removed")
        } footer: {
            Text("Another of your devices removed it. The library on this Mac stays, but no longer syncs.")
        }
    }

    private var status: some View {
        Section {
            SyncFolderRow()
            SettingRow(title: "Last synced", detail: lastSynced) {
                if sync.isSyncing { ProgressView().controlSize(.small) }
                Button("Sync Now") { Task { await sync.sync() } }
                    .disabled(sync.isSyncing)
            }
            if let problem = sync.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            SettingRow(title: "Recovery code", detail: "It's the only way back in if you lose every device.") {
                Button("Change…") { sheet = .changeCode }
                    .disabled(sync.phase != .on)
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Everything in the sync folder is end-to-end encrypted.")
        }
    }

    private var lastSynced: String {
        if sync.phase == .catchingUp { return "Getting your library…" }
        return sync.lastSynced?.formatted(.dateTime.day().month().hour().minute()) ?? "Not yet"
    }

    private var devices: some View {
        Section {
            ForEach(sync.devices) { device in
                SettingRow(title: device.isThisDevice ? "\(device.name) (this Mac)" : device.name, detail: Self.lastSeen(device)) {
                    if !device.isThisDevice {
                        Button("Remove…") { removing = device }
                            .accessibilityLabel("Remove \(device.name)")
                    }
                }
            }
            Button("Add a Device…") { sheet = .addDevice }
                .disabled(sync.phase != .on)
        } header: {
            Text("Devices")
        }
    }

    private static func lastSeen(_ device: SyncDevice) -> String {
        device.lastSynced.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Hasn't synced yet"
    }

    private var warnings: some View {
        Section("Needs Attention") {
            ForEach(sync.warnings) { warning in
                WarningRow(warning: warning, onRecover: { sheet = .recover }, run: run)
            }
        }
    }
}

/// The sync folder, with a button to choose it.
struct SyncFolderRow: View {
    @Environment(SyncStore.self) private var sync
    @State private var isPicking = false

    var body: some View {
        SettingRow(title: "Sync folder", detail: sync.folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "Not chosen yet") {
            Button(sync.folder == nil ? "Choose…" : "Change…") { isPicking = true }
                // The library stays in the folder it was started in. It can
                // only be picked again when it got lost.
                .disabled(sync.folder != nil && (sync.phase == .on || sync.phase == .catchingUp) && sync.problem == nil)
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { sync.pickFolder(folder) }
        }
        .fileDialogMessage("Choose the same folder on all your devices.")
        .fileDialogConfirmationLabel("Use This Folder")
    }
}

private struct WarningRow: View {
    let warning: SyncWarning
    let onRecover: () -> Void
    let run: (@escaping @MainActor () async throws -> Void) -> Void
    @Environment(SyncStore.self) private var sync
    @State private var deviceName = "A device"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(SyncMessage.text(for: warning, device: deviceName), systemImage: "exclamationmark.triangle")
            HStack {
                switch warning {
                case .recoveryCodeChanged:
                    Button("OK") { sync.dismissRecoveryCodeWarning() }
                case .disputed:
                    Button("Use Recovery Code…", action: onRecover)
                    Button("Settled Here") { run { try await sync.giveUpOtherSides() } }
                case .held(let device):
                    Button("Remove It", role: .destructive) { run { try await sync.remove(device) } }
                    Button("Keep It") { run { try await sync.trust(device) } }
                case .quiet(let device):
                    Button("Remove It", role: .destructive) { run { try await sync.remove(device) } }
                case .leftOut, .otherVault, .damaged, .behind:
                    EmptyView()
                }
            }
        }
        .task(id: warning.device) {
            if let device = warning.device { deviceName = await sync.name(of: device) }
        }
    }
}

extension View {
    /// Shows an error until the person dismisses it.
    func problemAlert(_ message: Binding<String?>) -> some View {
        alert("Something Went Wrong", isPresented: message.isSet()) {} message: { Text(message.wrappedValue ?? "") }
    }
}
