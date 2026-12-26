import SwiftUI
import SyncKit

struct LibraryPage: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @State private var selection: Set<EntityID> = []
    @State private var order = [KeyPathComparator(\Track.title)]

    /// `LibraryStore` sorts away from the main thread, always upward.
    private var tracks: [Track] {
        order.first?.order == .reverse ? library.displayTracks.reversed() : library.displayTracks
    }

    var body: some View {
        @Bindable var library = library
        Group {
            if library.isEmpty {
                EmptyLibraryView()
            } else {
                VStack(spacing: 0) {
                    SyncNotices()
                    table
                }
            }
        }
        .navigationTitle("Library")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inlineLarge)
        #endif
        .navigationSubtitle(WindowText.count(library.displayTracks.count, "track"))
        .searchable(text: $library.searchText, prompt: "Title, artist, or album")
        .toolbar {
            ToolbarItem { RecognizeButton() }
            ToolbarItem {
                Button("Import…", systemImage: "square.and.arrow.down") { app.isPickingImport = true }
                    .labelStyle(.titleAndIcon)
                    .disabled(library.isImporting)
                    .help("Import a folder with audio files")
            }
        }
        .onAppear { order = [Self.comparator(for: library.sortOption)] }
        .onChange(of: order) { _, new in
            guard let first = new.first else { return }
            let option = Self.option(for: first)
            if library.sortOption != option { library.sortOption = option }
        }
        .onDisappear { library.searchText = "" }
    }

    @ViewBuilder
    private var table: some View {
        let tracks = tracks
        Table(of: Track.self, selection: $selection, sortOrder: $order) {
            TableColumn("Title", value: \.title) { track in
                TitleCell(track: track) { play(track, in: tracks) }.stores(of: app)
            }
            .width(min: 180, ideal: 190)
            TableColumn("Artist", value: \.artist) { TextCell(text: $0.artist, track: $0).stores(of: app) }
                .width(min: 90, ideal: 130)
            TableColumn("Album", value: \.album) { TextCell(text: $0.album, track: $0, isSecondary: true).stores(of: app) }
                .width(min: 90, ideal: 130)
            TableColumn("Time", value: \.duration) { TimeCell(track: $0).stores(of: app) }
                .width(min: 80, ideal: 80, max: 120)
                .alignment(.trailing)
        } rows: {
            ForEach(tracks) { track in
                TableRow(track).draggable(DraggedSong(track: track.id))
            }
        }
        .windowTableStyle()
        .contextMenu(forSelectionType: EntityID.self) { ids in
            let chosen = tracks.filter { ids.contains($0.id) }
            SongMenu(tracks: chosen) { if let first = chosen.first { play(first, in: tracks) } }
                .stores(of: app)
        } primaryAction: { ids in
            if let first = tracks.first(where: { ids.contains($0.id) }) { play(first, in: tracks) }
        }
        .onDeleteKey { app.songsToDelete = tracks.filter { selection.contains($0.id) } }
        .overlay {
            if tracks.isEmpty, !library.searchText.isEmpty, !library.isFiltering {
                ContentUnavailableView.search(text: library.searchText)
            }
        }
    }

    private func play(_ track: Track, in tracks: [Track]) {
        if let index = tracks.firstIndex(where: { $0.id == track.id }) { app.play(index, of: tracks) }
    }

    static func comparator(for option: LibraryStore.SortOption) -> KeyPathComparator<Track> {
        switch option {
        case .title: KeyPathComparator(\.title)
        case .artist: KeyPathComparator(\.artist)
        case .album: KeyPathComparator(\.album)
        case .duration: KeyPathComparator(\.duration)
        }
    }

    static func option(for comparator: KeyPathComparator<Track>) -> LibraryStore.SortOption {
        LibraryStore.SortOption.allCases.first { self.comparator(for: $0).keyPath == comparator.keyPath } ?? .title
    }
}
