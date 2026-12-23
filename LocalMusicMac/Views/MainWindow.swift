import SwiftUI
import SyncKit

struct MainWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var summary: String?

    private var isEmpty: Bool { library.tracks.isEmpty && library.playlists.isEmpty }

    var body: some View {
        @Bindable var app = app
        content
            .fileImporter(isPresented: $app.isPickingImport, allowedContentTypes: [.folder]) { result in
                if case .success(let folder) = result { library.importSongs(from: folder) }
            }
            .fileDialogMessage("LocalMusic keeps its own encrypted copy of the songs in the folder. The originals stay, so the songs take up space twice.")
            .fileDialogConfirmationLabel("Import")
            .onChange(of: library.importSummary) { _, new in
                if let new { summary = ImportText.summary(new) }
            }
            .alert("Import Finished", isPresented: $summary.isSet()) {} message: { Text(summary ?? "") }
            .alert("Something Went Wrong", isPresented: Binding(
                get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } }
            )) {} message: { Text(library.errorMessage ?? "") }
            .onChange(of: library.tracks) { _, _ in
                app.player.refreshTrackMetadata { library.track($0) }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch library.status {
        case .opening:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message, let isUnreadable):
            LibraryFailedView(message: message, isUnreadable: isUnreadable)
        case .ready where isEmpty:
            WelcomeView()
        case .ready:
            LibraryWindow()
        }
    }
}

struct LibraryFailedView: View {
    let message: String
    let isUnreadable: Bool
    @Environment(AppModel.self) private var app
    @State private var isConfirming = false

    var body: some View {
        ContentUnavailableView {
            Label("Library Can't Be Opened", systemImage: "lock.trianglebadge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await app.open() } }
                .buttonStyle(.borderedProminent)
            if isUnreadable {
                Button("Start Over…") { isConfirming = true }
            }
        }
        .confirmationDialog("Delete this Mac's copy?", isPresented: $isConfirming) {
            Button("Delete and Start Over", role: .destructive) { Task { await app.open(startingOver: true) } }
        } message: {
            Text("Songs and changes that hadn't synced are lost. Then import your folder again, or add this Mac to your synced library.")
        }
    }
}
