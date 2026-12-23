import SwiftUI
import SyncKit

struct PlaylistPage: View {
    let id: EntityID
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @State private var selection: Set<String> = []
    @State private var query = ""
    @State private var isAddingSongs = false

    /// A place in the playlist. Without a track, the song was deleted on
    /// another device or hasn't arrived yet.
    private struct Row: Identifiable {
        let id: String
        let track: Track?
        /// The place among those that can be played.
        let queueIndex: Int
    }

    private var playlist: Playlist { library.playlist(id) ?? Playlist(id: id, name: "") }

    private var allRows: [Row] {
        // `track(_:)` isn't observed, but the list of tracks is.
        _ = library.tracks.count
        var playable = 0
        return playlist.entries.map { entry in
            let track = library.track(entry.track)
            defer { if track != nil { playable += 1 } }
            return Row(id: entry.id, track: track, queueIndex: playable)
        }
    }

    private func matches(_ row: Row) -> Bool {
        guard !query.isEmpty else { return true }
        guard let track = row.track else { return false }
        return [track.title, track.artist, track.album].contains { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let playlist = playlist, all = allRows, queue = all.compactMap(\.track), rows = all.filter(matches)
        VStack(spacing: 0) {
            PlaylistHeader(playlist: playlist, queue: queue, missing: all.count - queue.count) { isAddingSongs = true }
            table(rows, queue)
        }
        .overlay {
            if all.isEmpty {
                ContentUnavailableView(
                    "Empty Playlist", systemImage: "music.note",
                    description: Text("Drag tracks here from your library, or choose Add Tracks.")
                )
                .allowsHitTesting(false)
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle(playlist.name)
        .searchable(text: $query, prompt: "Title, artist, or album")
        .sheet(isPresented: $isAddingSongs) { AddTracksSheet(playlist: id) }
    }

    private func table(_ rows: [Row], _ queue: [Track]) -> some View {
        Table(of: Row.self, selection: $selection) {
            TableColumn("Title") { row in
                if let track = row.track {
                    TitleCell(track: track) { app.play(row.queueIndex, of: queue) }
                } else {
                    Label("Song not in your library", systemImage: "questionmark.square.dashed")
                        .foregroundStyle(.secondary)
                        .help("It was deleted on another device, or hasn't arrived yet.")
                }
            }
            .width(min: 180, ideal: 190)
            TableColumn("Artist") { row in
                if let track = row.track { TextCell(text: track.artist, track: track) }
            }
            .width(min: 90, ideal: 130)
            TableColumn("Album") { row in
                if let track = row.track { TextCell(text: track.album, track: track, isSecondary: true) }
            }
            .width(min: 90, ideal: 130)
            TableColumn("Time") { row in
                if let track = row.track { TimeCell(track: track) }
            }
            .width(min: 80, ideal: 80, max: 120)
            .alignment(.trailing)
        } rows: {
            ForEach(rows) { row in
                TableRow(row).draggable(DraggedSong(track: row.track?.id, entry: row.id))
            }
            .dropDestination(for: DraggedSong.self) { place, songs in drop(songs, at: place, in: rows) }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let chosen = rows.filter { ids.contains($0.id) }
            if !chosen.isEmpty {
                SongMenu(tracks: chosen.compactMap(\.track), onRemove: { library.removeEntries(ids, from: id) }) {
                    play(ids, in: rows, queue)
                }
            }
        } primaryAction: { ids in
            play(ids, in: rows, queue)
        }
        .onDeleteCommand { library.removeEntries(selection, from: id) }
    }

    private func play(_ ids: Set<String>, in rows: [Row], _ queue: [Track]) {
        if let row = rows.first(where: { ids.contains($0.id) && $0.track != nil }) { app.play(row.queueIndex, of: queue) }
    }

    /// Moves songs of this playlist, and adds those from elsewhere.
    private func drop(_ songs: [DraggedSong], at place: Int, in rows: [Row]) {
        PlaylistDrop(songs, at: rows[safe: place]?.id, in: playlist).apply(to: library, id)
    }
}

/// What dropping songs on a playlist's table does to it.
struct PlaylistDrop: Equatable {
    /// The places of the entries that move, and where to.
    var moved = IndexSet()
    var destination: Int
    /// Songs from elsewhere, which go to `destination` too.
    var added: [EntityID] = []

    /// - Parameter entry: the entry that they were dropped above, or `nil`
    ///   for the end.
    init(_ songs: [DraggedSong], at entry: String?, in playlist: Playlist) {
        let places = Dictionary(uniqueKeysWithValues: playlist.entries.enumerated().map { ($1.id, $0) })
        destination = entry.flatMap { places[$0] } ?? playlist.entries.count
        for song in songs {
            if let place = song.entry.flatMap({ places[$0] }) {
                moved.insert(place)
            } else if let track = song.track {
                added.append(track)
            }
        }
    }

    @MainActor
    func apply(to library: LibraryStore, _ id: EntityID) {
        if !moved.isEmpty { library.moveEntries(from: moved, to: destination, in: id) }
        guard !added.isEmpty, let count = library.playlist(id)?.entries.count else { return }
        library.add(added, to: id)
        if destination < count { library.moveEntries(from: IndexSet(count..<count + added.count), to: destination, in: id) }
    }
}

private struct PlaylistHeader: View {
    let playlist: Playlist
    let queue: [Track]
    let missing: Int
    let onAdd: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let elsewhere = queue.filter { !library.isOnDevice($0) }
        HStack(spacing: 20) {
            PlaylistMosaic(playlist: playlist, size: 116)
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name).font(.title.bold()).lineLimit(2)
                Text(MacText.playlistSummary(tracks: playlist.entries.count, elsewhere: elsewhere.count, missing: missing))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Button("Play All", systemImage: "play.fill") { app.play(0, of: queue) }
                        .buttonStyle(.borderedProminent)
                        .disabled(queue.isEmpty)
                    Button("Add Tracks…", action: onAdd)
                    if !elsewhere.isEmpty {
                        Button("Download \(elsewhere.count)") { app.download(elsewhere) }
                    }
                }
                .controlSize(.large)
                .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 8, leading: 20, bottom: 20, trailing: 20))
    }
}

struct AddTracksSheet: View {
    let playlist: EntityID
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var tracks: [Track] = []
    @State private var chosen: Set<EntityID> = []

    private func byTitle(_ tracks: [Track]) -> [Track] {
        tracks.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $query, prompt: Text("Title, artist, or album"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .padding()
            Divider()
            List(tracks) { track in
                Toggle(isOn: Binding(
                    get: { chosen.contains(track.id) },
                    set: { if $0 { chosen.insert(track.id) } else { chosen.remove(track.id) } }
                )) {
                    HStack(spacing: 10) {
                        ArtworkView(artwork: track.artwork, pointSize: 32)
                            .frame(width: 32, height: 32)
                            .clipShape(.rect(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title).fontWeight(.medium)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer()
                        Text(MacText.time(track.duration)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .toggleStyle(.checkbox)
            }
            .overlay { if tracks.isEmpty, !query.isEmpty { ContentUnavailableView.search(text: query) } }
        }
        .task(id: query) { tracks = byTitle(library.searchTracks(query: query)) }
        .frame(width: 520, height: 420)
        .navigationTitle("Add Tracks")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(chosen.isEmpty ? "Add" : "Add \(chosen.count)") {
                    library.add(byTitle(library.tracks.filter { chosen.contains($0.id) }).map(\.id), to: playlist)
                    dismiss()
                }
                .disabled(chosen.isEmpty)
            }
        }
    }
}
