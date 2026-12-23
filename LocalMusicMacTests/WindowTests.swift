import AppKit
import SwiftUI
import SyncKit
import Testing
@testable import LocalMusic

/// Opens the app's windows with a small library, and saves pictures of them
/// when the environment names a folder in `SCREENSHOTS`, as CI does.
@MainActor
@Suite(.serialized)
struct WindowTests {
    private struct Song {
        let title: String, artist: String, album: String, duration: Double, hue: CGFloat
    }

    private static let songs = [
        Song(title: "Blue Hour", artist: "Mira Vale", album: "Northern Light", duration: 221, hue: 0.60),
        Song(title: "Carousel", artist: "The Paper Kites Club", album: "Fairground", duration: 187, hue: 0.08),
        Song(title: "Driftwood", artist: "Mira Vale", album: "Northern Light", duration: 254, hue: 0.60),
        Song(title: "Echo Park", artist: "Sunday Radio", album: "Long Way Home", duration: 203, hue: 0.33),
        Song(title: "Falling Slow", artist: "Ines Okoro", album: "Rooms", duration: 312, hue: 0.80),
        Song(title: "Golden Mile", artist: "Sunday Radio", album: "Long Way Home", duration: 176, hue: 0.33),
        Song(title: "Harbor", artist: "Ines Okoro", album: "Rooms", duration: 3765, hue: 0.80),
        Song(title: "Kite Weather", artist: "The Paper Kites Club", album: "Fairground", duration: 198, hue: 0.08)
    ]

    private static func artwork(_ hue: CGFloat) throws -> Data {
        let color = NSColor(hue: hue, saturation: 0.65, brightness: 0.75, alpha: 1).cgColor
        return try Fixtures.picture(width: 600, height: 600) { context in
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
            context.setFillColor(CGColor(gray: 1, alpha: 0.35))
            context.fillEllipse(in: CGRect(x: 150, y: 150, width: 300, height: 300))
        }
    }

    /// An app with eight songs and three playlists. Some audio isn't there.
    private func app(_ folder: TestFolder) async throws -> AppModel {
        let vault = try folder.vault("Studio Mac"), shared = SharedArtwork()
        var ids: [EntityID] = []
        for song in Self.songs {
            let file = try folder.file("import/\(song.title).mp3", Data(song.title.utf8))
            var metadata = SongMetadata(title: song.title)
            (metadata.artist, metadata.album, metadata.duration) = (song.artist, song.album, song.duration)
            metadata.artwork = try Self.artwork(song.hue)
            metadata.lyrics = TrackLyrics(synced: (0..<12).map { SyncedLyricLine(timestamp: Double($0) * 5, text: "Line \($0 + 1) of \(song.title)") })
            let id = try MusicVault.trackID(forFileAt: file)
            _ = try await vault.addSong(id, fileAt: file, metadata: metadata, artwork: shared)
            ids.append(id)
        }
        let defaults = try #require(UserDefaults(suiteName: "WindowTests"))
        let app = AppModel(sync: SyncStore(bookmark: FolderBookmark(key: "none", userDefaults: defaults), defaults: defaults))
        await app.library.open { vault }
        app.library.sortOption = .title
        app.player.use(vault.engine, artwork: app.library.artwork)
        await app.sync.start(app.library)
        for (name, songs) in [("Morning Coffee", [0, 1, 3, 4, 7]), ("Night Drive", [2, 6]), ("Running", [5, 3, 1, 0])] {
            let playlist = try #require(app.library.createPlaylist(name: name))
            app.library.add(songs.map { ids[$0] }, to: playlist.id)
        }
        await app.library._testWaitForEdits()
        await app.library._testWaitForApply()
        return app
    }

    private func show(_ view: some View, _ app: AppModel, _ name: String, size: CGSize, isDark: Bool = false) async throws {
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: 60, y: 60), size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        let controller = NSHostingController(rootView: view
            .environment(app).environment(app.library).environment(app.player).environment(app.sync))
        controller.sceneBridgingOptions = .all
        window.contentViewController = controller
        window.setContentSize(size)
        window.makeKeyAndOrderFront(nil)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.close()
        }
        try await Task.sleep(for: .seconds(1.5))
        #expect(controller.view.frame.width > 300)

        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOTS"] else { return }
        let file = URL(fileURLWithPath: folder).appendingPathComponent(name + ".png")
        let picture = window.attachedSheet ?? window
        // test.yml takes the picture, because this app may not. Elsewhere, draw
        // the window instead. That leaves out what is made of glass.
        let request = file.deletingPathExtension().appendingPathExtension("window")
        try Data(String(picture.windowNumber).utf8).write(to: request, options: .atomic)
        for _ in 0..<50 where FileManager.default.fileExists(atPath: request.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        try? FileManager.default.removeItem(at: request)
        guard !FileManager.default.fileExists(atPath: file.path) else { return }
        guard let view = picture.contentView?.superview, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])?.write(to: file)
    }

    private func showSheet(_ view: some View, _ app: AppModel, _ name: String) async throws {
        try await show(Color.clear.sheet(isPresented: .constant(true)) {
            view.environment(app).environment(app.library).environment(app.player).environment(app.sync)
        }, app, name, size: CGSize(width: 800, height: 600))
    }

    private static let large = CGSize(width: 1100, height: 720)

    @Test func library() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        app.player.currentTrack = app.library.displayTracks[3]
        try await show(MainWindow(), app, "library", size: Self.large)
        try await show(MainWindow(), app, "library-dark", size: Self.large, isDark: true)
        try await show(MainWindow(), app, "library-small", size: CGSize(width: 880, height: 480))
    }

    @Test func playlist() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        app.page = .playlist(try #require(app.library.playlists.first).id)
        try await show(MainWindow(), app, "playlist", size: Self.large)
    }

    @Test func nowPlaying() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        app.page = .nowPlaying
        try await show(MainWindow(), app, "now-playing-empty", size: Self.large)
        app.player.currentTrack = app.library.displayTracks[4]
        app.player.duration = 312
        app.player.currentTime = 32
        try await show(MainWindow(), app, "now-playing", size: Self.large)
        try await show(MainWindow(), app, "now-playing-dark", size: Self.large, isDark: true)
    }

    @Test func welcome() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), app = AppModel()
        await app.library.open { vault }
        try await show(MainWindow(), app, "welcome", size: Self.large)
    }

    @Test func settings() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        let size = CGSize(width: 560, height: 580)
        try await show(SettingsWindow(), app, "settings-sync-off", size: size)
        let engine = try #require(app.sync.engine)
        try await engine.start(savedCode: RecoveryCode())
        await app.sync.refresh()
        try await show(SettingsWindow(), app, "settings-sync", size: size)
        app.settingsTab = .library
        try await show(SettingsWindow(), app, "settings-library", size: size)
        app.settingsTab = .about
        try await show(SettingsWindow(), app, "settings-about", size: size)
    }

    @Test func sheets() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        let engine = try #require(app.sync.engine)
        try await showSheet(StartSyncSheet(engine: engine), app, "sheet-start")
        try await showSheet(JoinSheet(engine: engine, hasLibrary: true), app, "sheet-join")
        try await showSheet(AddTracksSheet(playlist: try #require(app.library.playlists.first).id), app, "sheet-add-tracks")
        try await showSheet(NewPlaylistSheet(), app, "sheet-new-playlist")
        try await engine.start(savedCode: RecoveryCode())
        try await showSheet(AddDeviceSheet(engine: engine), app, "sheet-add-device")
    }
}
