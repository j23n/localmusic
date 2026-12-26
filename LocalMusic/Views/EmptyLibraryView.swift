import SwiftUI

/// The first page until there are songs. Importing them belongs here and into
/// the settings, and has nothing to do with sync.
struct EmptyLibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync

    var body: some View {
        VStack(spacing: 0) {
            SyncNotices()
            Group {
                if library.isImporting {
                    importing
                } else if sync.isGettingLibrary {
                    Spacer()
                } else {
                    empty
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("No Music Yet", systemImage: "music.note")
        } description: {
            Text("Import copies songs and playlists into LocalMusic. Your files stay where they are.")
        } actions: {
            Button("Import Music…") { app.isPickingImport = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            // Someone who starts over, or whose songs an earlier version
            // played in their folder.
            if let folder = library.musicFolder {
                Button("Import “\(folder.lastPathComponent)” Again") { Task { await library.importAgain() } }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
    }

    private var importing: some View {
        ContentUnavailableView {
            Label("Importing Your Songs", systemImage: "square.and.arrow.down")
        } description: {
            ImportProgressView().frame(maxWidth: 280)
        } actions: {
            Button("Stop") { library.cancelImport() }
        }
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
