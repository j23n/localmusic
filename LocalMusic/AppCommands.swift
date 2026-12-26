#if os(macOS)
import SwiftUI
import SyncKit

/// The menus of a Mac.
struct AppCommands: Commands {
    let app: AppModel
    @Environment(\.openURL) private var openURL

    private var isReady: Bool { app.library.status == .ready }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Playlist…") { app.newPlaylistSongs = [] }
                .keyboardShortcut("n")
                .disabled(!isReady)
            Divider()
            Button("Import a Folder…") { app.isPickingImport = true }
                .keyboardShortcut("o")
                .disabled(!isReady || app.library.isImporting)
            Button("Export Library…") { app.pendingExport = AppModel.Export(tracks: app.library.tracks, playlists: app.library.playlists) }
                .disabled(app.library.tracks.isEmpty || app.exportProgress != nil)
            Divider()
            Button("Sync Now") { Task { await app.sync.sync() } }
                .keyboardShortcut("r")
                .disabled(app.sync.phase == .off || app.sync.isSyncing)
        }

        CommandGroup(before: .sidebar) {
            Button("Library") { app.page = .library }
                .keyboardShortcut("1")
            Button("Now Playing") { app.page = .nowPlaying }
                .keyboardShortcut("2")
            Divider()
        }

        CommandMenu("Playback") {
            PlaybackCommands(player: app.player)
            Divider()
            Button("Recognize Music…") { app.isRecognizing = true }
                .disabled(!isReady)
        }

        CommandGroup(replacing: .help) {
            Button("LocalMusic on GitHub") {
                if let url = AboutSettings.gitHub { openURL(url) }
            }
        }
    }
}

/// A view of its own, so that the other menus aren't made again while a song
/// plays.
private struct PlaybackCommands: View {
    @Bindable var player: AudioPlayerManager

    var body: some View {
        Button(player.isPlaying ? "Pause" : "Play") { player.togglePlayPause() }
            .keyboardShortcut("p")
            .disabled(player.currentTrack == nil)
        Button("Next") { player.next() }
            .keyboardShortcut(.rightArrow)
            .disabled(player.currentTrack == nil)
        Button("Previous") { player.previous() }
            .keyboardShortcut(.leftArrow)
            .disabled(player.currentTrack == nil)
        Divider()
        Button("Increase Volume") { player.volume = min(player.volume + 0.1, 1) }
            .keyboardShortcut(.upArrow)
        Button("Decrease Volume") { player.volume = max(player.volume - 0.1, 0) }
            .keyboardShortcut(.downArrow)
        Divider()
        Toggle("Shuffle", isOn: Binding(get: { player.shuffleEnabled }, set: { _ in player.toggleShuffle() }))
        Picker("Repeat", selection: $player.repeatMode) {
            Text("Off").tag(RepeatMode.off)
            Text("All").tag(RepeatMode.all)
            Text("One").tag(RepeatMode.one)
        }
    }
}

@MainActor
enum SpaceBar {
    private static var monitor: Any?

    /// Lets the space bar play and pause, unless someone is typing or has
    /// moved the focus to a button.
    static func control(_ player: AudioPlayerManager) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isPlain = event.charactersIgnoringModifiers == " "
                && event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            let isHandled = isPlain && MainActor.assumeIsolated {
                guard player.currentTrack != nil, let window = event.window, window.attachedSheet == nil,
                      window.firstResponder === window || window.firstResponder is NSTableView else { return false }
                player.togglePlayPause()
                return true
            }
            return isHandled ? nil : event
        }
    }
}
#endif
