import SwiftUI

/// The songs in a narrow window.
struct LibraryView: View {
    // Intentionally does NOT observe `AudioPlayerManager`: that would force
    // a body re-render on every 0.5 s playback tick. Per-row playback state
    // is read inside `TrackRowButton`, where the cost is bounded.
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync

    var body: some View {
        @Bindable var library = library
        NavigationStack {
            Group {
                if library.isEmpty {
                    EmptyLibraryView()
                } else {
                    trackListView
                        .pageSearch(text: $library.searchText, prompt: "Search by title, artist, or album")
                }
            }
            .refreshable { await sync.sync() }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { RecognizeButton().labelStyle(.iconOnly) }
                if !library.isEmpty { ToolbarItem(placement: .primaryAction) { sortMenu } }
                ToolbarItem(placement: .primaryAction) { SettingsButton() }
            }
        }
    }

    // MARK: - Subviews

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: Binding(
                get: { library.sortOption },
                set: { library.sortOption = $0 }
            )) {
                ForEach(LibraryStore.SortOption.allCases) { option in
                    Label(option.label, systemImage: option.icon).tag(option)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        // Without its arrow, all three buttons fit into a Mac's narrow window.
        .menuIndicator(.hidden)
        .accessibilityLabel("Sort")
    }

    @ViewBuilder
    private var trackListView: some View {
        let sections = library.sections
        let total = library.displayTracks.count
        List {
            // Not in sections: a Mac would add an empty row as their header, as
            // high as the title bar.
            SyncNotices()
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets())

            if let progress = library.importProgress, progress.total > 0 {
                HStack {
                    ProgressView(value: Double(progress.completed),
                                 total: Double(max(progress.total, 1)))
                    Text("\(progress.completed)/\(progress.total)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .listRowSeparator(.hidden)
            }

            if total == 0 {
                Text(library.searchText.isEmpty
                     ? "No tracks."
                     : "No matches for “\(library.searchText)”")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 30)
                    .listRowSeparator(.hidden)
            } else {
                Text("\(total) track\(total == 1 ? "" : "s")")
                    .font(.caption)
                    .fontWeight(.medium)
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(.primary)
                    .listRowSeparator(.hidden)
                    .listRowInsets(.vertical, 2)

                ForEach(sections, id: \.title) { section in
                    Section {
                        ForEach(section.tracks) { track in
                            TrackRowButton(track: track)
                                .listRowSeparator(.hidden)
                                .listRowInsets(.vertical, 0)
                        }
                    } header: {
                        Text(section.title)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                            .listRowInsets(.vertical, 4)
                    }
                }
            }
        }
        .denseList()
        .contentMargins(.bottom, 80, for: .scrollContent)
    }
}

// MARK: - Row helpers

/// Wraps a `TrackRow` with the play action and the song's context menu.
/// Pulled out so SwiftUI doesn't re-evaluate the entire `LibraryView` body
/// each time `player.currentTrack` ticks.
private struct TrackRowButton: View {
    let track: Track
    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayerManager.self) private var player
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(action: play) {
            TrackRow(track: track,
                     isCurrent: player.currentTrack?.id == track.id,
                     isActivelyPlaying: player.isPlaying && player.currentTrack?.id == track.id)
        }
        .rowButton()
        .contextMenu { SongMenu(tracks: [track], onPlay: play) }
    }

    private func play() {
        let queue = library.displayTracks
        if let index = queue.firstIndex(where: { $0.id == track.id }) { app.play(index, of: queue) }
    }
}

// MARK: - Track Row

struct TrackRow: View {
    let track: Track
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var widthClass
    var isCurrent: Bool = false
    var isActivelyPlaying: Bool = false

    init(track: Track, isCurrent: Bool = false, isActivelyPlaying: Bool = false) {
        self.track = track
        self.isCurrent = isCurrent
        self.isActivelyPlaying = isActivelyPlaying
    }

    /// Compatibility for call sites not yet updated.
    init(track: Track, isPlaying: Bool) {
        self.track = track
        self.isCurrent = isPlaying
        self.isActivelyPlaying = isPlaying
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                ArtworkView(artwork: track.artwork, pointSize: 52, showsPlaceholderIcon: !isActivelyPlaying)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                if isCurrent {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.black.opacity(0.4))
                        .frame(width: 52, height: 52)
                    if isActivelyPlaying {
                        NowPlayingBars()
                            .frame(width: 16, height: 14)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .foregroundColor(isCurrent ? Color.accentColor : .primary)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Only a large iPhone on its side has the room.
            if widthClass == .regular {
                Text(track.album)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !library.isOnDevice(track) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Not on \(Device.this)")
            }

            Text(SongTime.text(track.duration))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                // So that the albums line up. It fits a song of some hours.
                .frame(minWidth: widthClass == .regular ? 56 : nil, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
    }
}
