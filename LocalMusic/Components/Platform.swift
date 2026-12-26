import SwiftUI

// What differs between a Mac, an iPad and an iPhone, in one place. The screens
// themselves are the same.

/// This device, as the app's texts and the other devices call it.
@MainActor
enum Device {
    #if os(macOS)
    static let this = "this Mac"
    static let kind = "mac"
    static var name: String { Host.current().localizedName ?? "Mac" }
    #else
    private static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    static var this: String { isPad ? "this iPad" : "this iPhone" }
    static var kind: String { isPad ? "ipad" : "iphone" }
    static var name: String { UIDevice.current.name }
    #endif
}

@MainActor
enum Clipboard {
    static func copy(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

@MainActor
enum SystemSettings {
    /// Where the person lets apps use the microphone.
    static var microphone: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}

extension Color {
    /// What's behind a page.
    static var page: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
}

extension View {
    /// A small title in the bar. A Mac has no other.
    func inlineTitle() -> some View {
        #if os(macOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// For a list whose rows are buttons: they look like rows on a Mac, too.
    func rowButton() -> some View {
        #if os(macOS)
        buttonStyle(.plain)
        #else
        self
        #endif
    }

    /// For a field with a code.
    func codeInput() -> some View {
        #if os(macOS)
        font(.body.monospaced()).autocorrectionDisabled()
        #else
        font(.body.monospaced()).autocorrectionDisabled().textInputAutocapitalization(.characters)
        #endif
    }

    /// The size of a sheet with a list. Only a Mac's sheets need one.
    func listSheetSize() -> some View {
        #if os(macOS)
        frame(width: 520, height: 420)
        #else
        self
        #endif
    }

    /// The size of a sheet with a picture and a few buttons.
    func pageSheetSize() -> some View {
        #if os(macOS)
        frame(width: 400, height: 540)
        #else
        self
        #endif
    }

    /// Search for a page in a narrow window or a sheet. A Mac's toolbar has no
    /// room for it there, so it's above the content.
    func pageSearch(text: Binding<String>, prompt: String) -> some View {
        #if os(macOS)
        safeAreaInset(edge: .top, spacing: 0) {
            TextField("Search", text: text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
        }
        #else
        searchable(text: text, prompt: Text(prompt))
        #endif
    }

    /// A plain list with little room between its sections.
    func denseList() -> some View {
        #if os(macOS)
        listStyle(.plain).environment(\.defaultMinListRowHeight, 0)
        #else
        listStyle(.plain)
            .listSectionSpacing(0)
            .environment(\.defaultMinListRowHeight, 0)
            .environment(\.defaultMinListHeaderHeight, 0)
        #endif
    }

    /// Shows an error until the person dismisses it.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Something Went Wrong", isPresented: message.isSet()) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

extension Binding {
    /// Whether there is a value. Setting it to `false` removes the value.
    func isSet<Wrapped: Sendable>() -> Binding<Bool> where Value == Wrapped? {
        Binding<Bool>(get: { wrappedValue != nil }, set: { if !$0 { wrappedValue = nil } })
    }
}
