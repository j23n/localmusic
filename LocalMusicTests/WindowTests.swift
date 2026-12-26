#if os(macOS)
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
    /// An app with the sample library.
    private func app(_ folder: TestFolder) async throws -> AppModel {
        let sample = try await SampleLibrary(folder, deviceName: "Studio Mac")
        return AppModel(player: sample.player, library: sample.library, sync: sample.sync)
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
        // tools/with-pictures.sh takes the picture, because this app may not.
        // Without it, draw the window instead. That leaves out what is made of glass.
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

    /// The first import replaces the welcome screen with the tables, while the
    /// window shows an alert.
    @Test func firstImport() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), suite = "LocalMusicTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let app = AppModel(library: LibraryStore(folderBookmark: FolderBookmark(key: "music", userDefaults: defaults)))
        await app.library.open { vault }
        for pitch in 1...12 { try folder.file("music/Song \(pitch).wav", wav(seconds: 1, pitch: Double(pitch * 100))) }
        try folder.file("music/Mix.m3u8", Data("Song 1.wav\nSong 2.wav\n".utf8))

        let window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.large), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: AppWindow(app: app) { _ in }
            .environment(app).environment(app.library).environment(app.player).environment(app.sync))
        window.setContentSize(Self.large)
        window.makeKeyAndOrderFront(nil)
        defer {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
            window.close()
        }
        try await Task.sleep(for: .seconds(1))
        app.library.importSongs(from: folder.url.appendingPathComponent("music"))
        for _ in 0..<100 where window.attachedSheet == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(window.attachedSheet != nil)
        #expect(app.library.tracks.count == 12)
        try await Task.sleep(for: .seconds(1.5))
        if let sheet = window.attachedSheet { window.endSheet(sheet) }
        try await Task.sleep(for: .seconds(1))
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
        try await show(AppWindow(app: app) { _ in }, app, "library", size: Self.large)
        try await show(AppWindow(app: app) { _ in }, app, "library-dark", size: Self.large, isDark: true)
        try await show(AppWindow(app: app) { _ in }, app, "library-small", size: CGSize(width: 780, height: 480))
    }

    /// A narrow window has tabs, as on an iPhone.
    @Test func narrow() async throws {
        let folder = try TestFolder(), app = try await app(folder), size = CGSize(width: 390, height: 720)
        app.player.currentTrack = app.library.displayTracks[3]
        try await show(AppWindow(app: app) { _ in }, app, "library-narrow", size: size)
        app.page = .nowPlaying
        try await show(AppWindow(app: app) { _ in }, app, "now-playing-narrow", size: size)
        app.page = .playlist(try #require(app.library.playlists.first).id)
        try await show(AppWindow(app: app) { _ in }, app, "playlist-narrow", size: size)
    }

    /// A window that becomes narrow shows the same page, and its lists start
    /// where they do in a window that opens narrow, right below the title.
    @Test func resizing() async throws {
        let folder = try TestFolder(), app = try await app(folder), narrow = CGSize(width: 420, height: 720)
        let playlist = AppModel.Page.playlist(try #require(app.library.playlists.first).id)
        var expected: [AppModel.Page: CGFloat] = [:]
        for page in [playlist, .library] {
            app.page = page
            let window = open(app, size: narrow)
            defer { window.close() }
            try await Task.sleep(for: .seconds(1))
            expected[page] = try listEnd(in: window)
        }

        app.page = playlist
        let window = open(app, size: Self.large)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))
        window.setContentSize(narrow)
        try await Task.sleep(for: .seconds(1))
        #expect(app.page == playlist)
        for page in [playlist, .library, playlist] {
            app.page = page
            try await Task.sleep(for: .seconds(1))
            #expect(try listEnd(in: window) == expected[page])
        }
        window.setContentSize(Self.large)
        try await Task.sleep(for: .seconds(1))
        #expect(app.page == playlist)
    }

    private func open(_ app: AppModel, size: CGSize) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(origin: CGPoint(x: 60, y: 60), size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        let controller = NSHostingController(rootView: AppWindow(app: app) { _ in }
            .environment(app).environment(app.library).environment(app.player).environment(app.sync))
        controller.sceneBridgingOptions = .all
        window.contentViewController = controller
        window.setContentSize(size)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// Where the last row of the page's list ends, from the top of the window.
    /// An empty row above the others moves it down.
    private func listEnd(in window: NSWindow) throws -> CGFloat {
        func tables(in view: NSView) -> [NSTableView] {
            if view.isHiddenOrHasHiddenAncestor { return [] }
            if let table = view as? NSTableView { return [table] }
            return view.subviews.flatMap(tables)
        }
        let content = try #require(window.contentView)
        let table = try #require(tables(in: content).max { $0.frame.width < $1.frame.width })
        try #require(table.numberOfRows > 0)
        return content.frame.height - table.convert(table.rect(ofRow: table.numberOfRows - 1), to: nil).minY
    }

    @Test func playlist() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        app.page = .playlist(try #require(app.library.playlists.first).id)
        try await show(AppWindow(app: app) { _ in }, app, "playlist", size: Self.large)
    }

    @Test func nowPlaying() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        app.page = .nowPlaying
        try await show(AppWindow(app: app) { _ in }, app, "now-playing-empty", size: Self.large)
        app.player.currentTrack = app.library.displayTracks[4]
        app.player.duration = 312
        app.player.currentTime = 32
        try await show(AppWindow(app: app) { _ in }, app, "now-playing", size: Self.large)
        try await show(AppWindow(app: app) { _ in }, app, "now-playing-dark", size: Self.large, isDark: true)
    }

    @Test func welcome() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), app = AppModel()
        await app.library.open { vault }
        try await show(AppWindow(app: app) { _ in }, app, "welcome", size: Self.large)
    }

    @Test func settings() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: "Studio Mac")
        let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync)
        let size = CGSize(width: 560, height: 620)
        try await show(SettingsView(), app, "settings-sync-off", size: size)
        let engine = try #require(app.sync.engine)
        try await engine.start(savedCode: RecoveryCode())
        await app.sync.refresh()
        try await show(SettingsView(), app, "settings-sync", size: size)
        try await sample.returnPlaylist(folder)
        try await show(SettingsView(), app, "settings-returned", size: size)
        app.settingsTab = .library
        try await show(SettingsView(), app, "settings-library", size: size)
        app.settingsTab = .about
        try await show(SettingsView(), app, "settings-about", size: size)
    }

    @Test func iCloud() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: "Studio Mac", cloud: MemoryCloud())
        let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync)
        let size = CGSize(width: 560, height: 620), engine = try #require(app.sync.engine)
        try await show(SettingsView(), app, "settings-icloud-off", size: size)
        try await showSheet(StartSyncView(engine: engine), app, "sheet-start-icloud")
        try await engine.start(savedCode: RecoveryCode())
        await app.sync.refresh()
        try await show(SettingsView(), app, "settings-icloud", size: size)
    }

    @Test func recognize() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: "Studio Mac")
        for (name, listener) in try [
            ("recognize-listening", SampleLibrary.endlessListener), ("recognize-found", SampleLibrary.listener()),
            ("recognize-no-match", SampleLibrary.listener(.noMatch)), ("recognize-no-microphone", SampleLibrary.listener(mayRecord: false)),
            ("recognize-failed", SampleLibrary.listener(.failed))
        ] {
            let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync, listener: listener)
            try await showSheet(RecognizeView(), app, name)
        }
    }

    @Test func sheets() async throws {
        let folder = try TestFolder(), app = try await app(folder)
        let engine = try #require(app.sync.engine)
        try await showSheet(StartSyncView(engine: engine), app, "sheet-start")
        try await showSheet(JoinSyncView(engine: engine, hasLibrary: true), app, "sheet-join")
        try await showSheet(AddTracksSheet(id: try #require(app.library.playlists.first).id), app, "sheet-add-tracks")
        try await engine.start(savedCode: RecoveryCode())
        try await showSheet(AddDeviceView(engine: engine), app, "sheet-add-device")
    }
}
#endif
