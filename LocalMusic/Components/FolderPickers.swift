import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Asks for a folder with songs, and imports it.
    func importPicker(isPresented: Binding<Bool>) -> some View {
        modifier(ImportPicker(isPresented: isPresented))
    }

    /// Asks where to put exported songs, and writes them.
    func exportPicker(_ export: Binding<AppModel.Export?>) -> some View {
        modifier(ExportPicker(export: export))
    }

    /// The system's picker for a folder. Its texts only show on a Mac.
    ///
    /// It belongs to a view of its own, because a view can have only one.
    func folderPicker(
        isPresented: Binding<Bool>, message: String, button: String, startsAt start: URL? = nil, onPick: @escaping (URL) -> Void
    ) -> some View {
        background {
            Color.clear
                .fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
                    switch result {
                    case .success(let folder): onPick(folder)
                    case .failure(let error): Log.ui.error("No folder was picked: \(error.localizedDescription)")
                    }
                }
                .fileDialogMessage(Text(message))
                .fileDialogConfirmationLabel(Text(button))
                .fileDialogDefaultDirectory(start)
        }
    }
}

private struct ImportPicker: ViewModifier {
    @Binding var isPresented: Bool
    @Environment(LibraryStore.self) private var library

    func body(content: Content) -> some View {
        #if DEBUG
        if let folder = UITest.musicFolder {
            content.onChange(of: isPresented) {
                if isPresented { library.importSongs(from: folder) }
                isPresented = false
            }
        } else {
            picker(content)
        }
        #else
        picker(content)
        #endif
    }

    private func picker(_ content: Content) -> some View {
        content.folderPicker(
            isPresented: $isPresented,
            message: "LocalMusic keeps its own encrypted copy of the songs in the folder. The originals stay, so the songs take up space twice.",
            button: "Import"
        ) { library.importSongs(from: $0) }
    }
}

private struct ExportPicker: ViewModifier {
    @Binding var export: AppModel.Export?
    @Environment(AppModel.self) private var app
    /// Kept apart, because the picker closes before it says what was picked.
    @State private var chosen: AppModel.Export?

    func body(content: Content) -> some View {
        content
            .folderPicker(
                isPresented: Binding(get: { export != nil }, set: { if !$0 { export = nil } }),
                message: "Choose where to put the folder with the exported songs. They aren't encrypted there.",
                button: "Export"
            ) { folder in
                if let chosen { app.export(chosen, to: folder) }
            }
            .onChange(of: export != nil) { _, isPicking in
                if isPicking { chosen = export }
            }
    }
}
