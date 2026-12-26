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
