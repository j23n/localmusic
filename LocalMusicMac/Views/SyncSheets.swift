import AppKit
import SwiftUI
import SyncKit

// The sheets for `SyncSetup.swift`.

// MARK: - Turning sync on

struct StartSyncSheet: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: StartSetup

    init(engine: SyncEngine) { _setup = State(initialValue: StartSetup(engine: engine)) }

    var body: some View {
        SetupSheet(title: "Turn On Sync", isWorking: setup.isWorking, onCancel: { dismiss() }) {
            if sync.folder == nil { FolderBox() }
            NewRecoveryCode(code: setup.code, isSaved: $setup.isSaved)
        } actions: {
            Button("Turn On Sync") { Task { await setup.start() } }
                .disabled(!setup.canStart || sync.folder == nil)
        }
        .problemAlert($setup.error)
        .onChange(of: setup.isDone) {
            dismiss()
            Task { try? await sync.afterChangingVault() }
        }
    }
}

/// Shows a new recovery code, and asks whether the person saved it.
private struct NewRecoveryCode: View {
    let code: RecoveryCode
    @Binding var isSaved: Bool

    var body: some View {
        Text("Save this recovery code in a password manager or on paper. If you lose all your devices, only this code opens your library. Anyone who has it and your sync folder can read everything.")
            .foregroundStyle(.secondary)
        CodeBox(groups: code.groups, text: code.text)
        Toggle("I've saved this code", isOn: $isSaved)
    }
}

// MARK: - Adding this Mac

struct JoinSheet: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: JoinSetup

    init(engine: SyncEngine, hasLibrary: Bool) {
        _setup = State(initialValue: JoinSetup(engine: engine, hasLibrary: hasLibrary))
    }

    var body: some View {
        SetupSheet(title: "Join Your Other Devices", isWorking: setup.step == .joined, onCancel: cancel) {
            switch setup.step {
            case .enterCode:
                Text("Choose the sync folder that your other devices use. Then open Settings on one of them, choose Add a Device, and type the code it shows.")
                    .foregroundStyle(.secondary)
                FolderBox()
                CodeField(title: "Code from your other device", groups: 5, text: $setup.text)
                    .onSubmit { if canContinue { setup.begin() } }
                if setup.hasLibrary { KeepLibraryToggle(keepsLibrary: $setup.keepsLibrary) }
            case .looking, .joined:
                Waiting(title: "Looking for the other device…", detail: "Keep the code open on it. This can take a minute when the sync folder is slow.")
            case .confirm(let number):
                NumberCheck(question: "Do both devices show this number?", number: number)
            case .waitingForApproval:
                Waiting(title: "Waiting for the other device…", detail: "Confirm the number there, too.")
            }
        } actions: {
            switch setup.step {
            case .enterCode:
                Button("Continue") { setup.begin() }.disabled(!canContinue)
            case .confirm:
                Button("They Match") { Task { await setup.confirm() } }
            case .looking, .waitingForApproval, .joined:
                EmptyView()
            }
        }
        .problemAlert($setup.error)
        .onChange(of: setup.step) { _, step in
            guard step == .joined else { return }
            dismiss()
            Task { try? await sync.afterChangingVault() }
        }
    }

    private var canContinue: Bool { setup.canContinue && sync.folder != nil }

    private func cancel() {
        Task { await setup.cancel() }
        dismiss()
    }
}

/// Asks what happens to the songs and playlists that are on this Mac.
private struct KeepLibraryToggle: View {
    @Binding var keepsLibrary: Bool

    var body: some View {
        Toggle(isOn: $keepsLibrary) {
            Text("Add the library on this Mac")
            Text(keepsLibrary
                 ? "Its songs and playlists go into the synced library."
                 : "Its songs and playlists are deleted. The files you imported stay where they are.")
        }
    }
}

// MARK: - Adding another device

struct AddDeviceSheet: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: OfferSetup

    init(engine: SyncEngine) { _setup = State(initialValue: OfferSetup(engine: engine)) }

    var body: some View {
        SetupSheet(title: "Add a Device", isWorking: setup.isWorking, onCancel: cancel) {
            if let request = setup.request {
                NumberCheck(question: "“\(request.name)” wants to join. Does it show this number?", number: request.confirmation)
            } else {
                Text("On the new device, choose the same sync folder and join your other devices. Then type this code. It works for 10 minutes, for one device.")
                    .foregroundStyle(.secondary)
                CodeBox(groups: setup.code.groups)
                Waiting(title: "Waiting for the new device…")
            }
        } actions: {
            if setup.request != nil {
                Button("They Match") { Task { await setup.approve() } }
                    .disabled(setup.isWorking)
            }
        }
        .problemAlert($setup.error)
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

struct RecoverSheet: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: RecoverSetup

    init(engine: SyncEngine, hasLibrary: Bool) {
        _setup = State(initialValue: RecoverSetup(engine: engine, hasLibrary: hasLibrary))
    }

    var body: some View {
        SetupSheet(title: "Recover Your Library", isWorking: setup.isWorking, onCancel: { dismiss() }) {
            if setup.sides.isEmpty {
                Text("Type the code you saved when you turned on sync.")
                    .foregroundStyle(.secondary)
                FolderBox()
                CodeField(title: "Recovery code", groups: 8, text: $setup.text)
                    .onSubmit { Task { await setup.look() } }
                    .disabled(setup.isWorking)
            } else {
                if setup.sides.count > 1 { sides }
                if setup.chosenSide != nil { devices }
                if setup.hasLibrary { KeepLibraryToggle(keepsLibrary: $setup.keepsLibrary) }
            }
        } actions: {
            if setup.sides.isEmpty {
                Button("Continue") { Task { await setup.look() } }
                    .disabled(!setup.canLook || sync.folder == nil)
            } else {
                Button("Recover") { Task { await setup.recover() } }
                    .disabled(setup.chosenSide == nil || setup.isWorking)
            }
        }
        .problemAlert($setup.error)
        .confirmationDialog("Some changes are missing", isPresented: $setup.isIncomplete) {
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

    @ViewBuilder
    private var sides: some View {
        Text("Your devices removed each other. Pick the list with the devices you still have.")
            .foregroundStyle(.secondary)
        Picker("Devices", selection: $setup.side) {
            ForEach(setup.sides) { side in
                Text(side.devices.map(\.name).formatted(.list(type: .and))
                     + ", changed \(side.changedAt.formatted(date: .abbreviated, time: .shortened))")
                    .tag(Optional(side.id))
            }
        }
        .pickerStyle(.radioGroup)
        .labelsHidden()
    }

    @ViewBuilder
    private var devices: some View {
        Text(setup.candidates.isEmpty
             ? "None of the other devices can be kept. You can add them again later."
             : "Which devices do you still have? The others are removed, and get nothing new.")
            .foregroundStyle(.secondary)
        ForEach(setup.candidates) { device in
            Toggle(device.name, isOn: Binding(
                get: { setup.keeping.contains(device.id) },
                set: { if $0 { setup.keeping.insert(device.id) } else { setup.keeping.remove(device.id) } }
            ))
        }
    }
}

struct ChangeCodeSheet: View {
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var setup: ChangeCodeSetup

    init(engine: SyncEngine) { _setup = State(initialValue: ChangeCodeSetup(engine: engine)) }

    var body: some View {
        SetupSheet(title: "Change Recovery Code", isWorking: setup.isWorking, onCancel: { dismiss() }) {
            CodeField(title: "Current recovery code", groups: 8, text: $setup.text)
            Divider()
            NewRecoveryCode(code: setup.newCode, isSaved: $setup.isSaved)
            Text("Keep the old code until this is done.").foregroundStyle(.secondary)
        } actions: {
            Button("Change Code") { Task { await setup.change() } }
                .disabled(!setup.canChange)
        }
        .problemAlert($setup.error)
        .onChange(of: setup.isDone) {
            dismiss()
            Task { await sync.sync() }
        }
    }
}

// MARK: - Parts

/// A title, the current step, and the buttons that go on or stop.
private struct SetupSheet<Content: View, Actions: View>: View {
    let title: String
    let isWorking: Bool
    let onCancel: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.bold())
            content.fixedSize(horizontal: false, vertical: true)
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isWorking)
                actions
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .toggleStyle(.checkbox)
        .padding(20)
        .frame(width: 440)
        .interactiveDismissDisabled()
    }
}

/// The sync folder in a box of its own.
private struct FolderBox: View {
    var body: some View {
        GroupBox { SyncFolderRow().labeledContentStyle(BoxedRow()).padding(6) }
    }
}

/// Looks like a row of a form, which only a form does by itself.
private struct BoxedRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Group(subviews: configuration.label) { texts in
                    texts.first
                    ForEach(texts.dropFirst()) { $0.font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            Spacer()
            configuration.content
        }
    }
}

/// A code in groups of four characters, easy to read. With `text`, it can be
/// copied.
private struct CodeBox: View {
    let groups: [String]
    var text: String?

    private var rows: [ArraySlice<String>] {
        let width = groups.count > 5 ? 4 : 5
        return stride(from: 0, to: groups.count, by: width).map { groups[$0..<min($0 + width, groups.count)] }
    }

    var body: some View {
        GroupBox {
            HStack {
                Grid(horizontalSpacing: 20, verticalSpacing: 10) {
                    ForEach(rows, id: \.startIndex) { row in
                        GridRow { ForEach(row.indices, id: \.self) { Text(row[$0]) } }
                    }
                }
                .frame(maxWidth: .infinity)
                .font(.title3.monospaced())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(groups.map { $0.map(String.init).joined(separator: " ") }.joined(separator: ", "))
                if let text {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                }
            }
            .padding(8)
        }
    }
}

private struct CodeField: View {
    let title: String
    /// How many groups of four characters the code has.
    let groups: Int
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            TextField(title, text: $text, prompt: Text(Array(repeating: "XXXX", count: groups).joined(separator: " ")))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .autocorrectionDisabled()
        }
    }
}

/// The number that both devices show.
private struct NumberCheck: View {
    let question: String
    let number: String

    var body: some View {
        Text(question)
        Text(number)
            .font(.system(size: 40, weight: .semibold).monospacedDigit())
            .frame(maxWidth: .infinity)
        Text("If the numbers differ, choose Cancel. Someone else may be trying to get into your library.")
            .foregroundStyle(.secondary)
    }
}

private struct Waiting: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading) {
                Text(title)
                if let detail { Text(detail).foregroundStyle(.secondary) }
            }
        }
    }
}
