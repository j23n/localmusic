#if os(iOS)
import SwiftUI
import SyncKit
import SyncKitUI
import Testing
import UIKit
@testable import LocalMusic

/// Shows the screens of the app for iPhone and iPad with a small library, and
/// keeps pictures of them with the test results. `WindowTests` does the same
/// on a Mac.
@MainActor
@Suite(.serialized)
struct ScreenTests {
    private func show(_ view: some View, _ sample: SampleLibrary, _ name: String, isDark: Bool = false, isWide: Bool = false,
                      isNarrow: Bool = false, scrollsToEnd: Bool = false) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        if isWide { await turn(scene, to: .landscapeRight) }
        let window = UIWindow(windowScene: scene)
        let hasTurned = window.frame.width > window.frame.height
        if isWide, !hasTurned { window.frame.size = CGSize(width: window.frame.height, height: window.frame.width) }
        // As if another app was beside it on an iPad.
        if isNarrow {
            window.frame.size.width = 390
            window.traitOverrides.horizontalSizeClass = .compact
        }
        window.overrideUserInterfaceStyle = isDark ? .dark : .light
        window.rootViewController = UIHostingController(rootView: view
            .environment(sample.library).environment(sample.player).environment(sample.sync).defaultAppStorage(sample.defaults))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await Task.sleep(for: .seconds(1.5))
        if scrollsToEnd {
            let list = try #require(firstList(in: window))
            let end = list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height
            list.contentOffset.y = max(end, -list.adjustedContentInset.top)
            try await Task.sleep(for: .seconds(0.5))
        }
        let isTurned = isWide && hasTurned
        if !isNarrow, isWide == isTurned, try await screenshot(name, isTurned: isTurned) {
            if isTurned { await turn(scene, to: .portrait) }
            return
        }
        // Without the shell, draw the window instead. That adds reflections
        // beside the sidebar of an iPad that the screen doesn't have.
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        Attachment.record(try #require(picture.pngData()), named: "\(name).png")
        if isTurned { await turn(scene, to: .portrait) }
    }

    /// Turns the screen, unless the system doesn't let the app.
    private func turn(_ scene: UIWindowScene, to orientation: UIInterfaceOrientationMask) async {
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { _ in }
        try? await Task.sleep(for: .seconds(1.5))
    }

    /// Asks tools/with-pictures.sh for a picture of the simulator's screen, with a file in
    /// the folder that the environment names in `SCREENSHOTS`.
    private func screenshot(_ name: String, isTurned: Bool) async throws -> Bool {
        guard let folder = ProcessInfo.processInfo.environment["SCREENSHOTS"] else { return false }
        let request = URL(fileURLWithPath: folder).appendingPathComponent("\(name).\(isTurned ? "turned" : "upright")")
        try Data().write(to: request)
        for _ in 0..<100 where FileManager.default.fileExists(atPath: request.path) {
            try await Task.sleep(for: .milliseconds(100))
        }
        let isDone = !FileManager.default.fileExists(atPath: request.path)
        if !isDone { try FileManager.default.removeItem(at: request) }
        return isDone
    }

    private func firstList(in view: UIView) -> UICollectionView? {
        (view as? UICollectionView) ?? view.subviews.lazy.compactMap { firstList(in: $0) }.first
    }

    /// An iPhone on its side has other size classes too. LocalMusicUITests
    /// turns the device.
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func app(_ sample: SampleLibrary, _ page: AppModel.Page = .library) -> AppModel {
        let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync)
        app.page = page
        return app
    }

    private func window(_ sample: SampleLibrary, _ page: AppModel.Page = .library) -> some View {
        AppWindow(app: app(sample, page)) { _ in }
    }

    @Test func library() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        try await show(window(sample), sample, "library")
        sample.showSong(3, at: 80)
        try await show(window(sample), sample, "library-playing")
        try await show(window(sample), sample, "library-dark", isDark: true)
        if isPad {
            try await show(window(sample), sample, "library-wide", isWide: true)
            try await show(window(sample), sample, "library-narrow", isNarrow: true)
        } else {
            try await show(window(sample), sample, "library-end", scrollsToEnd: true)
        }
    }

    @Test func nowPlaying() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        try await show(window(sample, .nowPlaying), sample, "now-playing-empty")
        sample.showSong(4, at: 32)
        // The setting outlives the player.
        let wasShuffling = sample.player.shuffleEnabled
        defer { sample.player.shuffleEnabled = wasShuffling }
        sample.player.shuffleEnabled = true
        try await show(window(sample, .nowPlaying), sample, "now-playing")
        try await show(window(sample, .nowPlaying), sample, "now-playing-dark", isDark: true)
        if isPad {
            try await show(window(sample, .nowPlaying), sample, "now-playing-wide", isWide: true)
            try await show(window(sample, .nowPlaying), sample, "now-playing-narrow", isNarrow: true)
        }
    }

    @Test func playlists() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        let playlist = try #require(sample.library.playlists.first)
        if isPad {
            sample.showSong(3, at: 80)
            try await show(window(sample, .playlist(playlist.id)), sample, "playlist")
            try await show(window(sample, .playlist(playlist.id)), sample, "playlist-wide", isWide: true)
        } else {
            try await show(window(sample, .playlists), sample, "playlists")
            try await show(window(sample, .playlist(playlist.id)), sample, "playlist")
        }
        let sheet = Color.clear.sheet(isPresented: .constant(true)) { AddTracksSheet(id: playlist.id) }
        try await show(sheet, sample, "add-tracks")
    }

    @Test func recognize() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        for (name, listener) in try [
            ("recognize-listening", SampleLibrary.endlessListener), ("recognize-found", SampleLibrary.listener()),
            ("recognize-no-match", SampleLibrary.listener(.noMatch)), ("recognize-no-microphone", SampleLibrary.listener(mayRecord: false)),
            ("recognize-failed", SampleLibrary.listener(.failed))
        ] {
            let app = AppModel(player: sample.player, library: sample.library, sync: sample.sync, listener: listener)
            app.isRecognizing = true
            try await show(AppWindow(app: app) { _ in }, sample, name)
        }
    }

    /// The first launch, then the empty library.
    @Test func firstLaunch() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        let vault = try folder.vault("Empty"), library = LibraryStore()
        let sync = SyncStore(places: folder.places(sample.defaults), defaults: sample.defaults)
        await library.open { vault }
        await sync.start(library)
        let app = AppModel(player: sample.player, library: library, sync: sync)
        let view = AppWindow(app: app) { _ in }.environment(library).environment(sync)
        try await show(view, sample, "welcome")
        sample.defaults.set(true, forKey: "hasBegun")
        try await show(view, sample, "empty")
        if isPad { try await show(view, sample, "empty-narrow", isNarrow: true) }
    }

    @Test func offer() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model, offersSync: true)
        try #require(sample.sync.model?.offersSync == true)
        try await show(window(sample), sample, "offer")
        if isPad { try await show(window(sample), sample, "offer-narrow", isNarrow: true) }
    }

    @Test func settings() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        let page = NavigationStack { SyncPage().inlineTitle() }
        try await show(SettingsView().environment(app(sample)), sample, "settings")
        try await show(page, sample, "sync-off")
        try await sample.turnOnSync()
        try await show(page, sample, "sync-on", scrollsToEnd: !isPad)
        try await sample.returnPlaylist(folder)
        try await show(page, sample, "sync-returned")
        let other = try TestFolder(), unsigned = try await SampleLibrary(other, deviceName: UIDevice.current.model, hasCloud: false)
        try await show(page, unsigned, "sync-without-icloud")
        try await unsigned.turnOnSync(through: other.url.appendingPathComponent("Music"))
        try await show(page, unsigned, "sync-folder")
        try await show(SettingsView().environment(app(unsigned)), unsigned, "settings-on")
    }
}
#endif
