import SwiftUI

/// A row of a form with something to do. A Mac has a small button beside what
/// it's for. On an iPhone or iPad, the whole row is the button.
struct ActionRow: View {
    private let title: String
    private let detail: String
    private let button: String
    private let asksMore: Bool
    private let action: () -> Void

    /// - Parameter asksMore: whether something else opens before anything
    ///   happens. A Mac's button says so with an ellipsis.
    init(_ title: String, _ detail: String, button: String, asksMore: Bool = false, action: @escaping () -> Void) {
        (self.title, self.detail, self.button, self.asksMore) = (title, detail, button, asksMore)
        self.action = action
    }

    var body: some View {
        #if os(macOS)
        LabeledContent {
            Button(asksMore ? button + "…" : button, action: action)
        } label: {
            Text(title)
            Text(detail)
        }
        #else
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(button)
                Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
            }
        }
        .accessibilityLabel(button)
        .accessibilityValue(detail)
        #endif
    }
}

/// What a sheet's main button does.
struct SetupAction {
    let title: String
    var isEnabled = true
    let run: () -> Void
}

/// A sheet with a form, a button to go on and one to cancel. The first is in
/// the form on an iPhone or iPad, and below it on a Mac.
struct SetupForm<Content: View>: View {
    let title: String
    var isWorking = false
    var action: SetupAction?
    let onCancel: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        #if os(macOS)
        Form {
            Section {} header: { Text(title).font(.title3.bold()) }
            content
        }
        .formStyle(.grouped)
        .toolbar {
            cancel
            if let action {
                ToolbarItem(placement: .confirmationAction) { button(action) }
            }
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .interactiveDismissDisabled()
        #else
        NavigationStack {
            Form {
                content
                if let action { Section { button(action) } }
            }
            .navigationTitle(title)
            .inlineTitle()
            .toolbar { cancel }
        }
        .interactiveDismissDisabled()
        #endif
    }

    private var cancel: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel", action: onCancel).disabled(isWorking)
        }
    }

    private func button(_ action: SetupAction) -> some View {
        Button(action: action.run) {
            HStack {
                Text(action.title)
                if isWorking {
                    Spacer()
                    ProgressView().controlSize(.small)
                }
            }
        }
        .disabled(!action.isEnabled || isWorking)
        .accessibilityIdentifier("goOn")
    }
}

/// Opens a page of the settings. A Mac shows it in a sheet, because its
/// settings have no way back.
struct PageLink<Page: View>: View {
    let title: String
    @ViewBuilder let page: Page
    @State private var isOpen = false

    init(_ title: String, @ViewBuilder page: () -> Page) {
        self.title = title
        self.page = page()
    }

    var body: some View {
        #if os(macOS)
        LabeledContent(title) { Button("Show") { isOpen = true } }
            .sheet(isPresented: $isOpen) {
                NavigationStack {
                    page.toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { isOpen = false } }
                    }
                }
                .frame(width: 640, height: 480)
            }
        #else
        NavigationLink(title) { page }
        #endif
    }
}
