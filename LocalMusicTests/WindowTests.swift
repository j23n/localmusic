#if os(macOS)
import AppKit
import SwiftUI
import SyncKit
import SyncKitUI
import Testing
@testable import LocalMusic

/// Opens the app's windows with a small library, and saves pictures of them
/// when the environment names a folder in `SCREENSHOTS`, as CI does.
@MainActor
@Suite(.serialized)
struct WindowTests {
    /// What the windows remember, apart from the app's own.
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: "WindowTests-\(UUID().uuidString)")) }

    /// An app with the sample library.
    private func app(_ folder: TestFolder, hasCloud: Bool = true, offersSync: Bool = false) async throws -> AppModel {
        let sample = try await SampleLibrary(folder, deviceName: "Studio Mac", hasCloud: hasCloud, offersSync: offersSync)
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
            .environment(app).environment(app.library).environment(app.player).environment(app.sync).defaultAppStorage(defaults))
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

    /// An app that was started for the first time.
    private func emptyApp(_ folder: TestFolder) async throws -> AppModel {
        let vault = try folder.vault(), library = LibraryStore(folderBookmark: FolderBookmark(key: "music", userDefaults: defaults))
        let app = AppModel(library: library, sync: SyncStore(places: folder.places(defaults), defaults: defaults))
        await library.open { vault }
        await app.sync.start(library)
        return app
    }

    /// The first import replaces the empty page with the tables, while the
    /// window shows an alert.
    @Test func firstImport() async throws {
        let folder = try TestFolder(), app = try await emptyApp(folder)
        defaults.set(true, forKey: "hasBegun")
        for pitch in 1...12 { try folder.file("music/Song \(pitch).wav", wav(seconds: 1, pitch: Double(pitch * 100))) }
        try folder.file("music/Mix.m3u8", Data("Song 1.wav\nSong 2.wav\n".utf8))

        let window = NSWindow(contentRect: CGRect(origin: .zero, size: Self.large), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: AppWindow(app: app) { _ in }
            .environment(app).environment(app.library).environment(app.player).environment(app.sync).defaultAppStorage(defaults))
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
            .environment(app).environment(app.library).environment(app.player).environment(app.sync).defaultAppStorage(defaults))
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

    /// The first launch, then the empty library.
    @Test func firstLaunch() async throws {
        let folder = try TestFolder(), app = try await emptyApp(folder), narrow = CGSize(width: 390, height: 720)
        try await show(AppWindow(app: app) { _ in }, app, "welcome", size: Self.large)
        try await show(AppWindow(app: app) { _ in }, app, "welcome-narrow", size: narrow)
        defaults.set(true, forKey: "hasBegun")
        try await show(AppWindow(app: app) { _ in }, app, "empty", size: Self.large)
        try await show(AppWindow(app: app) { _ in }, app, "empty-narrow", size: narrow)
    }

    @Test func offer() async throws {
        let folder = try TestFolder(), app = try await app(folder, offersSync: true)
        try #require(app.sync.model?.offersSync == true)
        try await show(AppWindow(app: app) { _ in }, app, "offer", size: Self.large)
        try await show(AppWindow(app: app) { _ in }, app, "offer-narrow", size: CGSize(width: 390, height: 720))

        let other = try TestFolder(), unsigned = try await self.app(other, hasCloud: false, offersSync: true)
        try #require(unsigned.sync.model?.offersSync == true)
        try await show(AppWindow(app: unsigned) { _ in }, unsigned, "offer-without-icloud", size: Self.large)
    }

    /// The sidebar says how sync is doing.
    @Test func synced() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: "Studio Mac")
        try await sample.turnOnSync()
        let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync)
        // The songs go up after the first sync.
        for _ in 0..<100 where app.sync.model?.summary.kind != .good { try await Task.sleep(for: .milliseconds(100)) }
        #expect(app.sync.model?.summary.kind == .good)
        try await show(AppWindow(app: app) { _ in }, app, "synced", size: Self.large)
    }

    /// The offer above the songs leaves the page as high as the window.
    @Test func offerLeavesSongsInTheWindow() async throws {
        let folder = try TestFolder(), app = try await app(folder, offersSync: true)
        try #require(app.sync.model?.offersSync == true)
        let window = open(app, size: Self.large)
        defer { window.close() }
        try await Task.sleep(for: .seconds(1))
        let end = try listEnd(in: window)
        #expect(end > 200 && end < Self.large.height)
    }

    @Test func unreadableLibrary() async throws {
        let folder = try TestFolder(), app = AppModel(sync: SyncStore(places: folder.places(defaults), defaults: defaults))
        await app.library.open { throw SyncError.unreadableCopy }
        #expect(!app.library.status.isReady)
        try await show(AppWindow(app: app) { _ in }, app, "unreadable", size: Self.large)
    }

    @Test func settings() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: "Studio Mac")
        let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync)
        let size = CGSize(width: 560, height: 700)
        try await show(SettingsView(), app, "settings-sync-off", size: size)
        try await sample.turnOnSync()
        try await show(SettingsView(), app, "settings-sync", size: size)
        try await sample.returnPlaylist(folder)
        try await show(SettingsView(), app, "settings-returned", size: size)
        app.settingsTab = .library
        try await show(SettingsView(), app, "settings-library", size: size)
        let purchases = try await purchases(folder, app)
        let copying = AppModel(player: sample.player, library: sample.library, sync: sample.sync, purchases: purchases)
        copying.settingsTab = .library
        try await show(SettingsView(), copying, "settings-library-purchases", size: size)
        purchases.turnOff()
        app.settingsTab = .about
        try await show(SettingsView(), app, "settings-about", size: size)

        let other = try TestFolder(), unsigned = try await SampleLibrary(other, deviceName: "Studio Mac", hasCloud: false)
        let withoutCloud = AppModel(player: unsigned.player, library: unsigned.library, sync: unsigned.sync)
        try await show(SettingsView(), withoutCloud, "settings-without-icloud", size: size)
        try await unsigned.turnOnSync(through: other.url.appendingPathComponent("Music"))
        try await show(SettingsView(), withoutCloud, "settings-sync-folder", size: size)
    }

    /// Copies one purchase from a folder like the Music app's.
    private func purchases(_ folder: TestFolder, _ app: AppModel) async throws -> PurchaseStore {
        try await folder.purchase("Music/Media/Song.m4a", song: 1)
        let purchases = PurchaseStore(bookmark: FolderBookmark(key: "purchases", userDefaults: defaults), defaults: defaults, settlingTime: 0)
        purchases.start(app.library, sync: app.sync)
        purchases.turnOn(folder.url.appendingPathComponent("Music"))
        for _ in 0..<100 where purchases.copied.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(purchases.copied.count == 1)
        return purchases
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
        try await showSheet(AddTracksSheet(id: try #require(app.library.playlists.first).id), app, "sheet-add-tracks")
    }
}
#endif
