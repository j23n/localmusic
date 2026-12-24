import SwiftUI
import SyncKit

// MARK: - Playlist Item (resolved track or missing song)

private enum PlaylistItem: Identifiable {
    /// `queueIndex` is this item's offset among resolved tracks (missing
    /// rows skipped) — the play-queue `startIndex`, not `firstIndex` by id.
    case resolved(entry: String, track: Track, queueIndex: Int)
    case missing(entry: String)

    var id: String {
        switch self {
        case .resolved(let entry, _, _), .missing(let entry): entry
        }
    }
}

struct PlaylistDetailView: View {
    let id: EntityID
    @Environment(LibraryStore.self) private var library
    // Intentionally does NOT observe `AudioPlayerManager`: that would force
    // a body re-render on every 0.5 s playback tick. Per-row playback state
    // is read inside `PlaylistTrackRowButton`; Play All lives in its own
    // inner view so this list is not subscribed to the player.
    @State private var showAddTracks = false

    /// The entries with their tracks, worked out again only when something
    /// changed.
    @State private var cachedItems: [PlaylistItem] = []
    @State private var cachedResolvedTracks: [Track] = []

    /// Empty once the playlist was deleted, here or on another device.
    private var playlist: Playlist {
        library.playlist(id) ?? Playlist(id: id, name: "Deleted Playlist")
    }

    var body: some View {
        Group {
            if playlist.entries.isEmpty {
                emptyState
            } else {
                listBody
            }
        }
        .navigationTitle(playlist.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showAddTracks = true
                } label: {
                    Label("Add Tracks", systemImage: "plus")
                }
            }
            #if os(iOS)
            // On a Mac, the rows can always be moved.
            ToolbarItem(placement: .primaryAction) { EditButton() }
            #endif
        }
        .sheet(isPresented: $showAddTracks) {
            AddTracksSheet(id: id)
        }
        .onAppear { rebuildCaches() }
        .onChange(of: playlist.entries) { _, _ in rebuildCaches() }
        .onChange(of: library.tracks) { _, _ in rebuildCaches() }
    }

    // MARK: - Subviews

    private var emptyState: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 100, height: 100)
                Image(systemName: "music.note")
                    .font(.system(size: 40))
                    .foregroundColor(Color.accentColor)
            }
            Text("Empty Playlist")
                .font(.title3)
                .fontWeight(.medium)
            Text("Tap + to add tracks from your library.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var listBody: some View {
        let resolved = cachedResolvedTracks
        let items = cachedItems
        let missingCount = items.reduce(0) { acc, item in
            if case .missing = item { return acc + 1 }
            return acc
        }

        List {
            // Not in a section: a Mac would add an empty row as its header, as
            // high as the title bar.
            if !resolved.isEmpty { PlaylistPlayAllButton(resolved: resolved) }

            Section {
                ForEach(items) { item in
                    switch item {
                    case .resolved(let entry, let track, let queueIndex):
                        PlaylistTrackRowButton(
                            track: track,
                            resolvedQueue: resolved,
                            startIndex: queueIndex
                        ) { library.removeEntries([entry], from: id) }
                        .listRowSeparator(.hidden)
                        .listRowInsets(.vertical, 0)
                    case .missing:
                        MissingTrackRow()
                            .contextMenu {
                                Button("Remove from Playlist", systemImage: "minus.circle") {
                                    library.removeEntries([item.id], from: id)
                                }
                            }
                            .listRowSeparator(.hidden)
                            .listRowInsets(.vertical, 0)
                    }
                }
                .onMove { from, to in
                    library.moveEntries(from: from, to: to, in: id)
                }
                .onDelete { offsets in
                    library.removeEntries(Set(offsets.map { items[$0].id }), from: id)
                }
            } header: {
                if missingCount > 0 {
                    Text("\(resolved.count) track\(resolved.count == 1 ? "" : "s"), \(missingCount) missing")
                        .font(.caption)
                        .fontWeight(.medium)
                        .textCase(.uppercase)
                        .tracking(0.5)
                        .foregroundStyle(.primary)
                        .padding(.top, 8)
                } else if !resolved.isEmpty {
                    Text("\(resolved.count) track\(resolved.count == 1 ? "" : "s")")
                        .font(.caption)
                        .fontWeight(.medium)
                        .textCase(.uppercase)
                        .tracking(0.5)
                        .foregroundStyle(.primary)
                        .padding(.top, 8)
                }
            }
        }
        .denseList()
        .contentMargins(.bottom, 80, for: .scrollContent)
    }

    // MARK: - Caching

    private func rebuildCaches() {
        var items: [PlaylistItem] = []
        var resolved: [Track] = []
        items.reserveCapacity(playlist.entries.count)
        for entry in playlist.entries {
            if let track = library.track(entry.track) {
                // startIndex among resolved rows, so a second copy of the
                // same song (shared Track.id) still plays the tapped row.
                items.append(.resolved(entry: entry.id, track: track, queueIndex: resolved.count))
                resolved.append(track)
            } else {
                items.append(.missing(entry: entry.id))
            }
        }
        self.cachedItems = items
        self.cachedResolvedTracks = resolved
    }
}

// MARK: - Play All (isolated player access)

private struct PlaylistPlayAllButton: View {
    let resolved: [Track]
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        Button {
            if let first = resolved.first {
                player.play(track: first, queue: resolved, startIndex: 0)
            }
        } label: {
            HStack {
                Spacer()
                Label("Play All", systemImage: "play.fill")
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                Spacer()
            }
            .padding(.vertical, 10)
            .background(Color.accentColor, in: Capsule())
            .frame(maxWidth: 400)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 8, trailing: 20))
    }
}

// MARK: - Playlist Track Row

/// Wraps a `TrackRow` with the play action. Pulled out so SwiftUI doesn't
/// re-evaluate the entire `PlaylistDetailView` body each time the player
/// ticks. `startIndex` is the offset in `resolvedQueue`, not `firstIndex`
/// by `Track.id` — duplicate songs in the playlist play the tapped copy.
private struct PlaylistTrackRowButton: View {
    let track: Track
    let resolvedQueue: [Track]
    let startIndex: Int
    let onRemove: () -> Void
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        Button(action: play) {
            TrackRow(track: track,
                     isCurrent: player.currentTrack?.id == track.id,
                     isActivelyPlaying: player.isPlaying
                         && player.currentTrack?.id == track.id)
        }
        .rowButton()
        .contextMenu { SongMenu(tracks: [track], onRemove: onRemove, onPlay: play) }
    }

    private func play() { player.play(track: track, queue: resolvedQueue, startIndex: startIndex) }
}

// MARK: - Missing Track Row

/// A song that was deleted on another device, or that hasn't arrived yet.
struct MissingTrackRow: View {
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.orange.opacity(0.15))
                    .frame(width: 52, height: 52)
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("Missing Song")
                    .font(.callout)
                    .fontWeight(.medium)
                Text("Not in the library")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Add Tracks Sheet

struct AddTracksSheet: View {
    let id: EntityID
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var searchDraft = ""
    /// The songs that match, by title.
    @State private var tracks: [Track] = []
    @State private var debounceTask: Task<Void, Never>?

    /// The songs in the playlist when the sheet opened, and those chosen now.
    /// The playlist changes once, when the sheet closes.
    @State private var original: Set<EntityID> = []
    @State private var chosen: Set<EntityID> = []
    /// Newly chosen songs, in the order they were tapped.
    @State private var added: [EntityID] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(tracks) { track in
                    let included = chosen.contains(track.id)
                    Button {
                        toggle(track)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundColor(included ? Color.accentColor : .secondary)

                            TrackRow(track: track)
                        }
                    }
                    .rowButton()
                    .accessibilityAddTraits(included ? .isSelected : [])
                    .listRowSeparator(.hidden)
                    .listRowInsets(.vertical, 4)
                }
            }
            .denseList()
            .pageSearch(text: $searchDraft, prompt: "Search library")
            .onChange(of: searchDraft) { _, newValue in
                debounceTask?.cancel()
                debounceTask = Task {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    if Task.isCancelled { return }
                    tracks = library.searchTracks(query: newValue).byTitle
                }
            }
            .navigationTitle("Add Tracks")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        commitIfNeeded()
                        dismiss()
                    }
                }
            }
            .onAppear {
                original = Set(library.playlist(id)?.entries.map(\.track) ?? [])
                chosen = original
                tracks = library.searchTracks(query: searchDraft).byTitle
            }
            .onDisappear {
                commitIfNeeded()
            }
        }
        .listSheetSize()
    }

    private func toggle(_ track: Track) {
        if chosen.remove(track.id) != nil {
            added.removeAll { $0 == track.id }
        } else {
            chosen.insert(track.id)
            if !original.contains(track.id) { added.append(track.id) }
        }
    }

    private func commitIfNeeded() {
        let removed = original.subtracting(chosen)
        let entries = library.playlist(id)?.entries.filter { removed.contains($0.track) } ?? []
        library.removeEntries(Set(entries.map(\.id)), from: id)
        library.add(added, to: id)
        // "Done" and closing the sheet both come here.
        original = chosen
        added = []
    }
}
