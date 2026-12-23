import SwiftUI

/// What the window shows until there are songs.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var isJoining = false

    var body: some View {
        #if os(macOS)
        content
        #else
        NavigationStack {
            content.toolbar {
                ToolbarItem(placement: .primaryAction) { SettingsButton() }
            }
        }
        #endif
    }

    private var content: some View {
        // Scrolls when the text is large, or the window small.
        ViewThatFits(in: .vertical) {
            page
            ScrollView { page }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $isJoining) {
            if let engine = sync.engine { JoinSyncView(engine: engine, hasLibrary: false) }
        }
    }

    private var page: some View {
        VStack(spacing: 14) {
            picture.accessibilityHidden(true)
            if library.isImporting {
                importing
            } else if sync.phase == .catchingUp {
                Text("Getting Your Library").font(.title.bold())
                ProgressView().controlSize(.small)
            } else {
                welcome
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
        .padding(32)
    }

    private var picture: some View {
        #if os(macOS)
        Image(nsImage: NSApplication.shared.applicationIconImage)
            .resizable()
            .frame(width: 128, height: 128)
        #else
        Image(systemName: "music.note.house")
            .font(.system(size: 64))
            .foregroundStyle(.secondary)
            .padding(.bottom, 8)
        #endif
    }

    @ViewBuilder
    private var welcome: some View {
        Text("Welcome to LocalMusic").font(.title.bold())
        Text("Import a folder of audio files to get started. LocalMusic keeps its own encrypted copy, ready to sync to your other devices.")
            .font(.title3)
            .foregroundStyle(.secondary)
        VStack(spacing: 10) {
            // An earlier version of the app played the songs in this folder.
            if let folder = library.musicFolder {
                button("Import “\(folder.lastPathComponent)”") { Task { await library.importAgain() } }
                    .buttonStyle(.borderedProminent)
                button("Import Another Folder…") { app.isPickingImport = true }
                    .buttonStyle(.bordered)
            } else {
                button("Import a Folder…") { app.isPickingImport = true }
                    .buttonStyle(.borderedProminent)
            }
            if sync.phase == .off {
                button("Join Your Other Devices…") { isJoining = true }
                    .buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .frame(maxWidth: 280)
        .padding(.top, 8)
        // An import that found nothing.
        if let summary = library.importSummary {
            Text(ImportText.summary(summary)).font(.callout).foregroundStyle(.secondary)
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).lineLimit(1).frame(maxWidth: .infinity)
        }
    }

    private var importing: some View {
        VStack(spacing: 8) {
            Text("Importing Your Songs").font(.title.bold())
            ImportProgressView()
            Button("Stop") { library.cancelImport() }
        }
        .frame(maxWidth: 280)
    }
}

/// How far the import is.
struct ImportProgressView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        VStack(spacing: 8) {
            if let progress = library.importProgress, progress.total > 0 {
                ProgressView(value: Double(progress.completed), total: Double(progress.total))
            } else {
                ProgressView().controlSize(.small)
            }
            Text(ImportText.progress(library.importProgress))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
