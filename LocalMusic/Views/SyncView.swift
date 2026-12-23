import SwiftUI
import SyncKit

/// Settings › Sync: turning it on, the devices, and what needs a decision.
struct SyncView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(LibraryStore.self) private var library

    private enum Sheet: String, Identifiable {
        case start, join, recover, addDevice, changeCode
        var id: Self { self }
    }

    @State private var sheet: Sheet?
    @State private var removing: SyncDevice?
    @State private var error: String?

    private var hasLibrary: Bool { !library.tracks.isEmpty || !library.playlists.isEmpty }

    var body: some View {
        Form {
            if !sync.warnings.isEmpty { warningsSection }
            switch sync.phase {
            case .off: setUpSection
            case .removed: removedSection
            case .catchingUp, .on:
                statusSection
                devicesSection
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Sync")
        .inlineTitle()
        .disabled(library.status != .ready)
        .task { await sync.refresh() }
        .sheet(item: $sheet) { sheet in
            if let engine = sync.engine {
                switch sheet {
                case .start: StartSyncView(engine: engine)
                case .join: JoinSyncView(engine: engine, hasLibrary: hasLibrary)
                case .recover: RecoverSyncView(engine: engine, hasLibrary: hasLibrary && sync.phase == .off)
                case .addDevice: AddDeviceView(engine: engine)
                case .changeCode: ChangeRecoveryCodeView(engine: engine)
                }
            }
        }
        .confirmationDialog(
            "Remove “\(removing?.name ?? "")”?", isPresented: $removing.isSet(), titleVisibility: .visible, presenting: removing
        ) { device in
            Button("Remove Device", role: .destructive) { run { try await sync.remove(device.id) } }
        } message: { _ in
            Text("It keeps the songs it has, but gets nothing new.")
        }
        .errorAlert($error)
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() } catch { self.error = SyncMessage.text(for: error) }
        }
    }

    // MARK: - Sections

    private var setUpSection: some View {
        Section {
            SyncPlaceRows()
            ActionRow("First device", "Starts a synced library with the songs on \(Device.this).", button: "Turn On Sync", asksMore: true) {
                sheet = .start
            }
            ActionRow("Another device already syncs", "Adds \(Device.this) to the library that your other devices sync.", button: "Join Your Other Devices", asksMore: true) {
                sheet = .join
            }
            recoverRow
        } footer: {
            switch sync.place {
            case .iCloud:
                Text("Your library is only on \(Device.this). Turn on sync to have it on all devices with your Apple Account. It's end-to-end encrypted, and counts toward your iCloud storage.")
            case .folder:
                Text("Your library is only on \(Device.this). Choose a folder that all your devices can reach, such as one in iCloud Drive or one that Syncthing keeps in step. Everything in it is end-to-end encrypted.")
            }
        }
    }

    private var removedSection: some View {
        Section {
            SyncPlaceRows()
            ActionRow("Add \(Device.this) again", "With a code from one of your other devices.", button: "Join Your Other Devices", asksMore: true) {
                sheet = .join
            }
            recoverRow
        } header: {
            Text("Sync Has Stopped")
        } footer: {
            Text("Another of your devices removed \(Device.this). The library on it stays, but no longer syncs.")
        }
    }

    private var recoverRow: some View {
        ActionRow("Lost all your devices", "Opens your library with the recovery code.", button: "Use Recovery Code", asksMore: true) {
            sheet = .recover
        }
    }

    private var statusSection: some View {
        Section {
            SyncPlaceRows()
            ActionRow("Last synced", lastSynced, button: "Sync Now") { Task { await sync.sync() } }
                .disabled(sync.isSyncing)
            if sync.uploadsLeft > 0 { LabeledContent("Files to upload", value: sync.uploadsLeft, format: .number) }
            if sync.downloadsLeft > 0 { LabeledContent("Files to download", value: sync.downloadsLeft, format: .number) }
            if let problem = sync.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            ActionRow("Recovery code", "It's the only way back in if you lose every device.", button: "Change Recovery Code", asksMore: true) {
                sheet = .changeCode
            }
            .disabled(sync.phase != .on)
        } footer: {
            Text("Everything that syncs is end-to-end encrypted.")
        }
    }

    private var lastSynced: String {
        if sync.phase == .catchingUp { return "Getting your library…" }
        if sync.isSyncing { return "Syncing…" }
        #if os(macOS)
        return sync.lastSynced?.formatted(.dateTime.day().month().hour().minute()) ?? "Not yet"
        #else
        return sync.lastSynced.map { "Last synced \($0.formatted(.dateTime.day().month().hour().minute()))" } ?? "Not synced yet"
        #endif
    }

    private var devicesSection: some View {
        Section("Devices") {
            ForEach(sync.devices) { device in
                LabeledContent {
                    if !device.isThisDevice {
                        Button("Remove…") { removing = device }
                            .accessibilityLabel("Remove \(device.name)")
                    }
                } label: {
                    Text(device.name)
                    Text(Self.lastSeen(device))
                }
            }
            ActionRow("New device", "Shows a code to type on the new device.", button: "Add a Device", asksMore: true) { sheet = .addDevice }
                .disabled(sync.phase != .on)
        }
    }

    private static func lastSeen(_ device: SyncDevice) -> String {
        if device.isThisDevice { return "This device" }
        return device.lastSynced.map { "Synced \($0.formatted(.relative(presentation: .named)))" } ?? "Hasn't synced yet"
    }

    private var warningsSection: some View {
        Section("Needs Attention") {
            ForEach(sync.warnings) { warning in
                WarningRow(warning: warning, onRemove: { id in
                    run { try await sync.remove(id) }
                }, onRecover: { sheet = .recover }, run: run)
            }
        }
    }
}

/// Where the library syncs, and the folder if it's one.
struct SyncPlaceRows: View {
    @Environment(SyncStore.self) private var sync

    var body: some View {
        if sync.hasCloud, sync.canChangePlace {
            Picker("Sync through", selection: Binding(get: { sync.place }, set: { sync.choose($0) })) {
                ForEach(SyncPlace.allCases, id: \.self) { Text(Self.name(of: $0)).tag($0) }
            }
        } else if sync.place == .iCloud {
            LabeledContent("Sync through", value: Self.name(of: .iCloud))
        }
        if sync.place == .folder { SyncFolderRow() }
    }

    private static func name(of place: SyncPlace) -> String {
        switch place {
        case .iCloud: "iCloud"
        case .folder: "A Folder"
        }
    }
}

/// The sync folder, with a button to choose it.
struct SyncFolderRow: View {
    @Environment(SyncStore.self) private var sync
    @State private var isPicking = false

    private var path: String {
        guard let folder = sync.folder else { return "Not chosen yet" }
        #if os(macOS)
        return (folder.path as NSString).abbreviatingWithTildeInPath
        #else
        return folder.lastPathComponent
        #endif
    }

    var body: some View {
        ActionRow("Sync folder", path, button: sync.folder == nil ? "Choose Sync Folder" : "Change Sync Folder", asksMore: true) {
            isPicking = true
        }
        // The library stays in the folder it was started in. It can only be
        // picked again when it got lost.
        .disabled(sync.folder != nil && (sync.phase == .on || sync.phase == .catchingUp) && sync.problem == nil)
        .folderPicker(isPresented: $isPicking, message: "Choose the same folder on all your devices.", button: "Use This Folder") {
            sync.pickFolder($0)
        }
    }
}

private struct WarningRow: View {
    let warning: SyncWarning
    let onRemove: (String) -> Void
    let onRecover: () -> Void
    let run: (@escaping @MainActor () async throws -> Void) -> Void

    @Environment(SyncStore.self) private var sync
    @State private var deviceName = "A device"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(SyncMessage.text(for: warning, device: deviceName), systemImage: "exclamationmark.triangle")
                .font(.callout)
            HStack {
                switch warning {
                case .cloudCleared:
                    Button("Put It Back in iCloud") { run { try await sync.startAgainInCloud() } }
                case .cloudAccountChanged:
                    Button("Use This Account") { run { try await sync.startAgainInCloud() } }
                case .recoveryCodeChanged:
                    Button("OK") { sync.dismissRecoveryCodeWarning() }
                case .disputed:
                    Button("Use Recovery Code…") { onRecover() }
                    Button("Settled Here") { run { try await sync.giveUpOtherSides() } }
                case .held(let device):
                    Button("Remove It", role: .destructive) { onRemove(device) }
                    Button("Keep It") { run { try await sync.trust(device) } }
                case .returned(let ids, _, _):
                    Button(ids.count == 1 ? "Delete It" : "Delete Them", role: .destructive) { sync.deleteReturned(ids) }
                    Button("OK") { sync.dismissReturned(ids) }
                case .quiet(let device):
                    Button("Remove It", role: .destructive) { onRemove(device) }
                case .leftOut, .otherVault, .needsNewerApp, .tooLarge, .damaged, .behind:
                    EmptyView()
                }
            }
            .buttonStyle(.bordered)
        }
        .task(id: warning.device) {
            if let device = warning.device { deviceName = await sync.name(of: device) }
        }
    }
}
