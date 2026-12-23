import CoreTransferable
import SwiftUI
import SyncKit
import UniformTypeIdentifiers

/// A song that's dragged onto a playlist, or to another place in one.
struct DraggedSong: Codable, Transferable {
    /// `nil` when the playlist has a song that isn't in the library.
    let track: EntityID?
    /// Its place, when it comes from a playlist.
    var entry: String?

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .localMusicSong)
    }
}

extension UTType {
    /// Declared in Info.plist.
    static let localMusicSong = UTType(exportedAs: "com.j23n.localmusic.song")
}

// MARK: - Table

extension View {
    /// Hands the app's stores to a cell or a menu of a table. A Mac's table can
    /// make its cells without the environment of the page, and then a cell that
    /// asks for a store stops the app.
    func stores(of app: AppModel) -> some View {
        environment(app).environment(app.library).environment(app.player).environment(app.sync)
    }

    /// Makes an iPad's table look like a Mac's: smaller text, and headers that
    /// aren't in the accent color.
    func windowTableStyle() -> some View {
        #if os(macOS)
        self
        #else
        font(.subheadline).tint(.primary).environment(\.defaultMinListRowHeight, 44)
        #endif
    }

    /// The delete key of a Mac. An iPad has the song's menu.
    func onDeleteKey(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onDeleteCommand(perform: action)
        #else
        self
        #endif
    }

    /// The title of a page that also shows it in its content. A Mac needs one
    /// for the window, and an iPad's toolbar would only repeat it.
    func windowTitle(_ title: String) -> some View {
        #if os(macOS)
        navigationTitle(title)
        #else
        toolbarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - Cells

/// The artwork, which plays the song, and the title.
struct TitleCell: View {
    let track: Track
    let onPlay: () -> Void
    @Environment(AudioPlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var isHovering = false

    #if os(macOS)
    private static let verticalPadding: CGFloat = 3
    #else
    /// An iPad's table adds 11 points above and below, and has no setting for
    /// it. This makes a row as high as on a Mac.
    private static let verticalPadding: CGFloat = -4
    #endif

    private var isCurrent: Bool { player.currentTrack?.id == track.id }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                ArtworkView(artwork: track.artwork, pointSize: 32, showsPlaceholderIcon: !isHovering && !isCurrent)
                    .frame(width: 32, height: 32)
                    .overlay { mark }
                    .clipShape(.rect(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(track.title)")
            Text(track.title)
                .fontWeight(.medium)
                // By name, because the table has another tint.
                .foregroundStyle(isCurrent ? Color("AccentColor") : Color.primary)
                .lineLimit(1)
                .help(track.title)
        }
        .opacity(library.isOnDevice(track) ? 1 : 0.5)
        .padding(.vertical, Self.verticalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }

    @ViewBuilder
    private var mark: some View {
        if isHovering && !(isCurrent && player.isPlaying) {
            Image(systemName: "play.fill")
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.5))
        } else if isCurrent {
            Group {
                if player.isPlaying { NowPlayingBars().frame(width: 13, height: 12) } else { Color.clear }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.5))
        }
    }
}

struct TextCell: View {
    let text: String
    let track: Track
    var isSecondary = false
    @Environment(LibraryStore.self) private var library

    var body: some View {
        Text(text)
            // Not `.secondary`, which an iPad's table makes lighter still.
            .foregroundStyle(isSecondary ? Color.secondary : Color.primary)
            .lineLimit(1)
            .opacity(library.isOnDevice(track) ? 1 : 0.5)
    }
}

/// The length, with a button to download a song that isn't here.
struct TimeCell: View {
    let track: Track
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library

    var body: some View {
        HStack(spacing: 6) {
            if app.downloading.contains(track.id) {
                ProgressView().controlSize(.mini)
            } else if !library.isOnDevice(track) {
                Button("Download \(track.title)", systemImage: "icloud.and.arrow.down") { app.download([track]) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Download")
            }
            Text(SongTime.text(track.duration))
                .monospacedDigit()
                .foregroundStyle(Color.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - Menu

/// What can be done with the chosen songs.
struct SongMenu: View {
    let tracks: [Track]
    /// In a playlist, takes them out of it.
    var onRemove: (() -> Void)?
    let onPlay: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync

    var body: some View {
        if !tracks.isEmpty {
            Button("Play", systemImage: "play", action: onPlay)
            Divider()
            if tracks.contains(where: { !library.isOnDevice($0) }) {
                Button("Download", systemImage: "icloud.and.arrow.down") { app.download(tracks) }
            }
            // Otherwise the next sync would fetch them again.
            if sync.phase == .on, !sync.keepsAllSongs, tracks.contains(where: library.isOnDevice) {
                Button("Remove Download", systemImage: "xmark.circle") { app.removeDownloads(of: tracks) }
            }
            #if os(iOS)
            if tracks.count == 1, let track = tracks.first, library.isOnDevice(track) {
                Button("Share Song", systemImage: "square.and.arrow.up") { Task { await library.share(track) } }
            }
            #endif
            Button(tracks.count == 1 ? "Export a Copy…" : "Export Copies…", systemImage: "folder") {
                app.pendingExport = AppModel.Export(tracks: tracks)
            }
            .disabled(app.exportProgress != nil)
            Divider()
            Menu("Add to Playlist", systemImage: "text.badge.plus") {
                Button("New Playlist…") { app.newPlaylistSongs = tracks.map(\.id) }
                Divider()
                ForEach(library.playlists) { playlist in
                    Button(playlist.name) { library.add(tracks.map(\.id), to: playlist.id) }
                }
            }
        }
        if let onRemove {
            Button("Remove from Playlist", systemImage: "minus.circle", action: onRemove)
        }
        if !tracks.isEmpty {
            Divider()
            Button("Delete from Library…", systemImage: "trash", role: .destructive) { app.songsToDelete = tracks }
        }
    }
}
