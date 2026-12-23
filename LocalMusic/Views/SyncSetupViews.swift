import SwiftUI
import SyncKit

// The sheets for `SyncSetup.swift`.

// MARK: - Turning sync on

struct StartSyncView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: StartSetup

    init(engine: SyncEngine) { _setup = State(initialValue: StartSetup(engine: engine)) }

    var body: some View {
        SetupForm(
            title: "Turn On Sync", isWorking: setup.isWorking,
            action: SetupAction(title: "Turn On Sync", isEnabled: setup.canStart && sync.isPlaceReady) { Task { await setup.start() } },
            onCancel: { dismiss() }
        ) {
            PlaceSection()
            RecoveryCodeSection(code: setup.code, isSaved: $setup.isSaved)
        }
        .errorAlert($setup.error)
        .onChange(of: setup.isDone) {
            dismiss()
            Task { try? await sync.afterChangingVault() }
        }
    }
}

/// Where to sync.
private struct PlaceSection: View {
    @Environment(SyncStore.self) private var sync

    var body: some View {
        Section {
            SyncPlaceRows()
        } footer: {
            switch sync.place {
            case .iCloud: Text("Use the same Apple Account on all your devices. Only they can read what LocalMusic puts there.")
            case .folder: Text("Choose the same folder on all your devices. Only they can read what LocalMusic puts there.")
            }
        }
    }
}

/// Shows a new recovery code, and asks whether the person saved it.
private struct RecoveryCodeSection: View {
    let code: RecoveryCode
    @Binding var isSaved: Bool

    var body: some View {
        Section {
            // The lines below these rows would start where their content does.
            CodeText(code.groups)
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            HStack {
                Button("Copy Code") { Clipboard.copy(code.text) }
                ShareLink("Save Code…", item: "LocalMusic recovery code: \(code.text)")
            }
            .buttonStyle(.bordered)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            Toggle("I've saved this code", isOn: $isSaved)
        } header: {
            Text("New recovery code")
        } footer: {
            Text("Keep it in a password manager or on paper. If you lose all your devices, only this code opens your library. Anyone who has it and gets into your iCloud or your sync folder can read everything.")
        }
    }
}

// MARK: - Adding a device, on the new one

struct JoinSyncView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: JoinSetup

    init(engine: SyncEngine, hasLibrary: Bool) {
        _setup = State(initialValue: JoinSetup(engine: engine, hasLibrary: hasLibrary))
    }

    private var action: SetupAction? {
        switch setup.step {
        case .enterCode: SetupAction(title: "Continue", isEnabled: setup.canContinue && sync.isPlaceReady) { setup.begin() }
        case .confirm: SetupAction(title: "The Numbers Match") { Task { await setup.confirm() } }
        case .looking, .waitingForApproval, .joined: nil
        }
    }

    var body: some View {
        SetupForm(title: "Join Your Other Devices", isWorking: setup.step == .joined, action: action, onCancel: cancel) {
            switch setup.step {
            case .enterCode:
                PlaceSection()
                Section {
                    CodeField("Code from your other device", groups: 5, text: $setup.text)
                } footer: {
                    Text("On a device that already syncs, open Settings › Sync, choose Add a Device, and type the code it shows.")
                }
                if setup.hasLibrary { KeepLibrarySection(keepsLibrary: $setup.keepsLibrary) }
            case .looking, .joined:
                WaitingSection("Looking for the other device…", "Keep the code open on it. This can take a minute.")
            case .confirm(let number):
                ConfirmationSection(number: number, question: "Does the other device show the same number?")
            case .waitingForApproval:
                WaitingSection("Waiting for the other device…", "Confirm the number there, too.")
            }
        }
        .errorAlert($setup.error)
        .onChange(of: setup.step) { _, step in
            guard step == .joined else { return }
            dismiss()
            Task { try? await sync.afterChangingVault() }
        }
    }

    private func cancel() {
        Task { await setup.cancel() }
        dismiss()
    }
}

/// Asks what happens to the songs and playlists that are on this device.
private struct KeepLibrarySection: View {
    @Binding var keepsLibrary: Bool

    var body: some View {
        Section {
            Toggle("Add the library on \(Device.this)", isOn: $keepsLibrary)
        } footer: {
            Text(keepsLibrary
                 ? "Its songs and playlists go into the synced library."
                 : "Its songs and playlists are deleted. The files you imported stay where they are.")
        }
    }
}

// MARK: - Adding a device, on one that syncs

struct AddDeviceView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: OfferSetup

    init(engine: SyncEngine) { _setup = State(initialValue: OfferSetup(engine: engine)) }

    private var action: SetupAction? {
        setup.request == nil ? nil : SetupAction(title: "The Numbers Match") { Task { await setup.approve() } }
    }

    var body: some View {
        SetupForm(title: "Add a Device", isWorking: setup.isWorking, action: action, onCancel: cancel) {
            if let request = setup.request {
                ConfirmationSection(
                    number: request.confirmation, question: "“\(request.name)” wants to join. Does it show the same number?"
                )
            } else {
                Section {
                    CodeText(setup.code.groups)
                } header: {
                    Text("Code for the new device")
                } footer: {
                    Text("On the new device, choose Join Your Other Devices, sync through the same \(sync.place == .iCloud ? "Apple Account" : "folder"), and type this code. It works for 10 minutes, for one device.")
                }
                WaitingSection("Waiting for the new device…", nil)
            }
        }
        .errorAlert($setup.error)
        .onAppear { setup.begin() }
        .onChange(of: setup.isDone) {
            dismiss()
            Task { await sync.sync() }
        }
    }

    private func cancel() {
        Task { await setup.cancel() }
        dismiss()
    }
}

// MARK: - The recovery code

struct RecoverSyncView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: RecoverSetup

    init(engine: SyncEngine, hasLibrary: Bool) {
        _setup = State(initialValue: RecoverSetup(engine: engine, hasLibrary: hasLibrary))
    }

    private var action: SetupAction {
        if setup.sides.isEmpty {
            SetupAction(title: "Continue", isEnabled: setup.canLook && sync.isPlaceReady) { Task { await setup.look() } }
        } else {
            SetupAction(title: "Recover Library", isEnabled: setup.chosenSide != nil) { Task { await setup.recover() } }
        }
    }

    var body: some View {
        SetupForm(title: "Recover Your Library", isWorking: setup.isWorking, action: action, onCancel: { dismiss() }) {
            if setup.sides.isEmpty {
                PlaceSection()
                Section {
                    CodeField("Recovery code", groups: 8, text: $setup.text).disabled(setup.isWorking)
                } footer: {
                    Text("The code you saved when you turned on sync.")
                }
            } else {
                if setup.sides.count > 1 { sidesSection }
                if setup.chosenSide != nil { devicesSection }
                if setup.hasLibrary { KeepLibrarySection(keepsLibrary: $setup.keepsLibrary) }
            }
        }
        .errorAlert($setup.error)
        .confirmationDialog("Some changes are missing", isPresented: $setup.isIncomplete, titleVisibility: .visible) {
            Button("Recover Without Them", role: .destructive) { Task { await setup.recover(acceptingLosses: true) } }
            Button("Wait", role: .cancel) {}
        } message: {
            Text("Some of what your devices wrote hasn't arrived. Try again later if you can. Otherwise those changes are lost.")
        }
        .onChange(of: setup.report) { _, report in
            guard let report else { return }
            dismiss()
            Task {
                await sync.finish(report)
                try? await sync.afterChangingVault()
            }
        }
    }

    private var sidesSection: some View {
        Section {
            Picker("Devices", selection: $setup.side) {
                ForEach(setup.sides) { side in
                    VStack(alignment: .leading) {
                        Text(side.devices.map(\.name).formatted(.list(type: .and)))
                        Text("Changed \(side.changedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(Optional(side.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            Text("Which list is right?")
        } footer: {
            Text("Your devices removed each other. Pick the list with the devices you still have.")
        }
    }

    private var devicesSection: some View {
        Section {
            ForEach(setup.candidates) { device in
                Toggle(device.name, isOn: Binding(
                    get: { setup.keeping.contains(device.id) },
                    set: { if $0 { setup.keeping.insert(device.id) } else { setup.keeping.remove(device.id) } }
                ))
            }
            if setup.candidates.isEmpty { Text("None can be kept").foregroundStyle(.secondary) }
        } header: {
            Text("Devices you still have")
        } footer: {
            Text("The others are removed, and get nothing new. You can add a device again later.")
        }
    }
}

struct ChangeRecoveryCodeView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: ChangeCodeSetup

    init(engine: SyncEngine) { _setup = State(initialValue: ChangeCodeSetup(engine: engine)) }

    var body: some View {
        SetupForm(
            title: "Change Recovery Code", isWorking: setup.isWorking,
            action: SetupAction(title: "Change Code", isEnabled: setup.canChange) { Task { await setup.change() } },
            onCancel: { dismiss() }
        ) {
            Section {
                CodeField("Current recovery code", groups: 8, text: $setup.text)
            } footer: {
                Text("Keep the old code until this is done.")
            }
            RecoveryCodeSection(code: setup.newCode, isSaved: $setup.isSaved)
        }
        .errorAlert($setup.error)
        .onChange(of: setup.isDone) {
            dismiss()
            Task { await sync.sync() }
        }
    }
}

// MARK: - Parts

/// A code in groups of four characters, easy to read and copy.
private struct CodeText: View {
    let groups: [String]

    init(_ groups: [String]) { self.groups = groups }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            grid(perRow: groups.count > 5 ? 4 : groups.count)
            // For large text.
            grid(perRow: 2)
        }
        .font(.title3.monospaced())
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(groups.map { $0.map(String.init).joined(separator: " ") }.joined(separator: ", "))
    }

    private func grid(perRow: Int) -> some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 12) {
            ForEach(Array(stride(from: 0, to: groups.count, by: perRow)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(start + perRow, groups.count), id: \.self) { Text(groups[$0]).fixedSize() }
                }
            }
        }
    }
}

private struct CodeField: View {
    let title: String
    /// How many groups of four characters the code has.
    let groups: Int
    @Binding var text: String

    init(_ title: String, groups: Int, text: Binding<String>) {
        self.title = title
        self.groups = groups
        _text = text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            TextField(title, text: $text, prompt: Text(Array(repeating: "XXXX", count: groups).joined(separator: " ")), axis: .vertical)
                .labelsHidden()
                .codeInput()
        }
    }
}

/// The number that both devices show.
private struct ConfirmationSection: View {
    let number: String
    let question: String

    var body: some View {
        Section {
            Text(number)
                .font(.largeTitle.monospacedDigit().bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        } header: {
            Text(question)
        } footer: {
            Text("If they're different, choose Cancel. Someone else may be trying to get into your library.")
        }
    }
}

private struct WaitingSection: View {
    let title: String
    let detail: String?

    init(_ title: String, _ detail: String?) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(title)
            }
        } footer: {
            if let detail { Text(detail) }
        }
    }
}
