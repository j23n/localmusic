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
    @State private var showFolderPicker = false
    @State private var removing: SyncDevice?
    @State private var isRemovingDownloads = false
    @State private var error: String?

    var body: some View {
        List {
            if !sync.warnings.isEmpty { warningsSection }
            folderSection
            switch sync.phase {
            case .off: if sync.folder != nil { setUpSection }
            case .removed: removedSection
            case .catchingUp, .on:
                statusSection
                devicesSection
                songsSection
                recoverySection
            }
        }
        .navigationTitle("Sync")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(library.status != .ready)
        .task { await sync.refresh() }
        .sheet(isPresented: $showFolderPicker) {
            DocumentPicker { sync.pickFolder($0) }
        }
        .sheet(item: $sheet) { sheet in
            NavigationStack {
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
            .interactiveDismissDisabled()
        }
        .confirmationDialog("Remove “\(removing?.name ?? "")”?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible, presenting: removing) { device in
            Button("Remove Device", role: .destructive) { run { try await sync.remove(device.id) } }
        } message: { _ in
            Text("It keeps the songs it has, but gets nothing new.")
        }
        .errorAlert($error)
    }

    private var hasLibrary: Bool { !library.tracks.isEmpty || !library.playlists.isEmpty }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await action() } catch { self.error = SyncMessage.text(for: error) }
        }
    }

    // MARK: - Sections

    private var folderSection: some View {
        Section {
            Button {
                showFolderPicker = true
            } label: {
                LabeledContent {
                    Text(sync.folder?.lastPathComponent ?? "Not selected")
                } label: {
                    Label("Sync Folder", systemImage: "folder")
                }
            }
            .tint(.primary)
            // The library stays in the folder it was started in. It can only
            // be picked again when it got lost.
            .disabled(sync.folder != nil && sync.phase != .off && sync.problem == nil)
        } footer: {
            Text("Choose the same folder on all your devices, such as one in iCloud Drive or one that Syncthing keeps in step. Only your devices can read what LocalMusic puts there.")
        }
    }

    private var setUpSection: some View {
        Section {
            Button("Turn On Sync") { sheet = .start }
            Button("Add This Device to a Synced Library") { sheet = .join }
            Button("Use a Recovery Code") { sheet = .recover }
        } footer: {
            Text("Turn on sync on your first device. On the others, add the device. The recovery code is for when you've lost all of them.")
        }
    }

    private var removedSection: some View {
        Section {
            Button("Add This Device Again") { sheet = .join }
            Button("Use a Recovery Code") { sheet = .recover }
        } header: {
            Text("This device was removed")
        } footer: {
            Text("Another of your devices removed this one. The library on it stays, but no longer syncs.")
        }
    }

    private var statusSection: some View {
        Section {
            Button {
                Task { await sync.sync() }
            } label: {
                LabeledContent {
                    if sync.isSyncing { ProgressView() }
                } label: {
                    Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .disabled(sync.isSyncing)
            if let lastSynced = sync.lastSynced {
                LabeledContent("Last Synced", value: lastSynced, format: .dateTime)
            }
            if sync.phase == .catchingUp { Text("Getting your library…").foregroundStyle(.secondary) }
            if sync.uploadsLeft > 0 { LabeledContent("Files to Upload", value: sync.uploadsLeft, format: .number) }
            if sync.downloadsLeft > 0 { LabeledContent("Files to Download", value: sync.downloadsLeft, format: .number) }
            if let problem = sync.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
    }

    private var devicesSection: some View {
        Section("Devices") {
            ForEach(sync.devices) { device in
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                    Text(device.isThisDevice ? "This device" : device.lastSynced.map {
                        "Last synced \($0.formatted(.relative(presentation: .named)))"
                    } ?? "Hasn't synced yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .swipeActions {
                    if !device.isThisDevice {
                        Button("Remove") { removing = device }.tint(.red)
                    }
                }
                .contextMenu {
                    if !device.isThisDevice {
                        Button("Remove Device", systemImage: "trash", role: .destructive) { removing = device }
                    }
                }
            }
            Button("Add a Device") { sheet = .addDevice }
                .disabled(sync.phase != .on)
        }
    }

    private var songsSection: some View {
        @Bindable var sync = sync
        return Section {
            Toggle("Keep All Songs on This Device", isOn: $sync.keepsAllSongs)
            if !sync.keepsAllSongs {
                Button("Remove Downloaded Songs") {
                    isRemovingDownloads = true
                    Task {
                        await sync.removeDownloads(of: library.tracks)
                        isRemovingDownloads = false
                    }
                }
                .disabled(isRemovingDownloads)
            }
        } footer: {
            Text(sync.keepsAllSongs
                 ? "New songs are downloaded while the app is open."
                 : "Songs are downloaded when you play them. Removing downloads keeps songs that aren't safe in the sync folder yet.")
        }
    }

    private var recoverySection: some View {
        Section {
            Button("Change Recovery Code") { sheet = .changeCode }
                .disabled(sync.phase != .on)
        } footer: {
            Text("The recovery code opens your library when you've lost all your devices. Nobody can reset it for you.")
        }
    }

    // MARK: - Warnings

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

private struct WarningRow: View {
    let warning: SyncWarning
    let onRemove: (String) -> Void
    let onRecover: () -> Void
    let run: (@escaping @MainActor () async throws -> Void) -> Void

    @Environment(SyncStore.self) private var sync
    @State private var deviceName = "A device"

    private var device: String? {
        switch warning {
        case .held(let device), .quiet(let device), .behind(let device): device
        default: nil
        }
    }

    private var text: String {
        switch warning {
        case .recoveryCodeChanged:
            "Another device changed the recovery code. The one you saved before no longer works."
        case .disputed:
            "Your devices removed each other, or the recovery code was changed on two of them at once. Until that's settled, nothing is deleted from the sync folder."
        case .held:
            "“\(deviceName)” was removed, but the device that removed it was removed too. Do you still have it? This device sends no changes until you decide."
        case .leftOut:
            "This device isn't on the list of devices any more, because another change to the list came first. Add it again from another device if this doesn't go away."
        case .otherVault(let wins):
            wins ? "Another device turned on sync at the same time. If it's yours, add this device to that library."
                : "Another device turned on sync at the same time. If it's yours, add it to this library."
        case .quiet:
            "“\(deviceName)” hasn't synced for more than two weeks. If you no longer have it, remove it."
        case .damaged(let count):
            count == 1 ? "A file in the sync folder is damaged. Some changes may not arrive."
                : "\(count) files in the sync folder are damaged. Some changes may not arrive."
        case .behind:
            "Changes from “\(deviceName)” don't arrive completely. Open LocalMusic on that device."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(text, systemImage: "exclamationmark.triangle")
                .font(.callout)
            HStack {
                switch warning {
                case .recoveryCodeChanged:
                    Button("OK") { sync.dismissRecoveryCodeWarning() }
                case .disputed:
                    Button("Use Recovery Code") { onRecover() }
                    Button("Settled Here") { run { try await sync.giveUpOtherSides() } }
                case .held(let device):
                    Button("Remove It", role: .destructive) { onRemove(device) }
                    Button("Keep It") { run { try await sync.trust(device) } }
                case .quiet(let device):
                    Button("Remove It", role: .destructive) { onRemove(device) }
                case .leftOut, .otherVault, .damaged, .behind:
                    EmptyView()
                }
            }
            .buttonStyle(.bordered)
        }
        .task(id: device) {
            if let device { deviceName = await sync.name(of: device) }
        }
    }
}

extension View {
    /// Shows an error until the person dismisses it.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Something Went Wrong", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
