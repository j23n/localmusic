import SwiftUI
import SyncKit

// The sheets for `SyncSetup.swift`. Each has its own navigation bar.

// MARK: - Turning sync on

struct StartSyncView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: StartSetup

    init(engine: SyncEngine) { _setup = State(initialValue: StartSetup(engine: engine)) }

    var body: some View {
        Form {
            RecoveryCodeSection(code: setup.code, isSaved: $setup.isSaved)
            Section {
                WorkButton("Turn On Sync", isWorking: setup.isWorking) { Task { await setup.start() } }
                    .disabled(!setup.canStart)
                    .accessibilityIdentifier("startSync")
            }
        }
        .sheetTitle("Turn On Sync", isWorking: setup.isWorking) { dismiss() }
        .errorAlert($setup.error)
        .onChange(of: setup.isDone) {
            dismiss()
            Task { try? await sync.afterChangingVault() }
        }
    }
}

/// Shows a new recovery code, and asks whether the person saved it.
private struct RecoveryCodeSection: View {
    let code: RecoveryCode
    @Binding var isSaved: Bool

    var body: some View {
        Section {
            CodeText(code.groups)
            ShareLink("Save Code", item: "LocalMusic recovery code: \(code.text)")
            Toggle("I've saved this code", isOn: $isSaved)
        } header: {
            Text("Recovery code")
        } footer: {
            Text("Keep it in a password manager or on paper. If you lose all your devices, only this code opens your library. Anyone who has it and your sync folder can read everything.")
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

    var body: some View {
        Form {
            switch setup.step {
            case .enterCode:
                Section {
                    CodeField("Code", text: $setup.text)
                } footer: {
                    Text("On a device that already syncs, open Settings › Sync › Add a Device, and enter the code it shows. Both need the same sync folder.")
                }
                if setup.hasLibrary { KeepLibrarySection(keepsLibrary: $setup.keepsLibrary) }
                Section {
                    Button("Continue") { setup.begin() }
                        .disabled(!setup.canContinue)
                }
            case .looking, .joined:
                WaitingSection("Looking for the other device…", "Keep the code open on it. This can take a minute when the sync folder is slow.")
            case .confirm(let number):
                ConfirmationSection(number: number, question: "Does the other device show the same number?",
                                    onMatch: { Task { await setup.confirm() } }, onMismatch: cancel)
            case .waitingForApproval:
                WaitingSection("Waiting for the other device…", "Confirm the number there, too.")
            }
        }
        .sheetTitle("Add This Device", isWorking: setup.step == .joined, onCancel: cancel)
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
            Toggle("Add This Device's Library", isOn: $keepsLibrary)
        } footer: {
            Text(keepsLibrary
                 ? "The songs and playlists on this device go into the synced library."
                 : "The songs and playlists on this device are deleted. The files you imported stay where they are.")
        }
    }
}

// MARK: - Adding a device, on one that syncs

struct AddDeviceView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: OfferSetup

    init(engine: SyncEngine) { _setup = State(initialValue: OfferSetup(engine: engine)) }

    var body: some View {
        Form {
            if let request = setup.request {
                ConfirmationSection(
                    number: request.confirmation,
                    question: "“\(request.name)” wants to join. Does it show the same number?",
                    onMatch: { Task { await setup.approve() } }, onMismatch: cancel
                )
                .disabled(setup.isWorking)
            } else {
                Section {
                    CodeText(setup.code.groups)
                } header: {
                    Text("Code for the new device")
                } footer: {
                    Text("On the new device, choose the same sync folder in Settings › Sync, then “Add This Device to a Synced Library”. The code works for 10 minutes, for one device.")
                }
                WaitingSection("Waiting for the new device…", nil)
            }
        }
        .sheetTitle("Add a Device", isWorking: setup.isWorking, onCancel: cancel)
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

// MARK: - Recovering

struct RecoverSyncView: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: RecoverSetup

    init(engine: SyncEngine, hasLibrary: Bool) {
        _setup = State(initialValue: RecoverSetup(engine: engine, hasLibrary: hasLibrary))
    }

    var body: some View {
        Form {
            Section {
                CodeField("Recovery code", text: $setup.text)
                    .disabled(!setup.sides.isEmpty || setup.isWorking)
            } footer: {
                Text("The code you saved when you turned on sync.")
            }

            if setup.sides.isEmpty {
                Section {
                    WorkButton("Continue", isWorking: setup.isWorking) { Task { await setup.look() } }
                        .disabled(!setup.canLook)
                }
            } else {
                if setup.sides.count > 1 { sidesSection }
                if setup.chosenSide != nil { devicesSection }
                if setup.hasLibrary { KeepLibrarySection(keepsLibrary: $setup.keepsLibrary) }
                Section {
                    WorkButton("Recover Library", isWorking: setup.isWorking) { Task { await setup.recover() } }
                        .disabled(setup.chosenSide == nil || setup.isWorking)
                }
            }
        }
        .sheetTitle("Recover Library", isWorking: setup.isWorking) { dismiss() }
        .errorAlert($setup.error)
        .confirmationDialog("Some changes are missing", isPresented: $setup.isIncomplete, titleVisibility: .visible) {
            Button("Recover Without Them", role: .destructive) { Task { await setup.recover(acceptingLosses: true) } }
            Button("Wait", role: .cancel) {}
        } message: {
            Text("The sync folder doesn't show everything your devices wrote. It may still be syncing, so try again later if you can. Otherwise those changes are lost.")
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
        Form {
            Section("Current code") {
                CodeField("Current recovery code", text: $setup.text)
            }
            RecoveryCodeSection(code: setup.newCode, isSaved: $setup.isSaved)
            Section {
                WorkButton("Change Code", isWorking: setup.isWorking) { Task { await setup.change() } }
                    .disabled(!setup.canChange)
            } footer: {
                Text("Keep the old code until this is done.")
            }
        }
        .sheetTitle("Change Recovery Code", isWorking: setup.isWorking) { dismiss() }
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
    @Binding var text: String

    init(_ title: String, text: Binding<String>) {
        self.title = title
        _text = text
    }

    var body: some View {
        TextField(title, text: $text, axis: .vertical)
            .font(.body.monospaced())
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }
}

private struct ConfirmationSection: View {
    let number: String
    let question: String
    let onMatch: () -> Void
    let onMismatch: () -> Void

    var body: some View {
        Section {
            Text(number)
                .font(.largeTitle.monospacedDigit().bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            Button("The Numbers Match") { onMatch() }
            Button("They're Different", role: .destructive) { onMismatch() }
        } header: {
            Text(question)
        } footer: {
            Text("If they're different, someone else may be trying to get into your library.")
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
                ProgressView()
                Text(title)
            }
        } footer: {
            if let detail { Text(detail) }
        }
    }
}

private struct WorkButton: View {
    let title: String
    let isWorking: Bool
    let action: () -> Void

    init(_ title: String, isWorking: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isWorking = isWorking
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if isWorking { ProgressView() }
            }
        }
    }
}

private extension View {
    func sheetTitle(_ title: String, isWorking: Bool, onCancel: @escaping () -> Void) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel).disabled(isWorking)
                }
            }
    }
}
