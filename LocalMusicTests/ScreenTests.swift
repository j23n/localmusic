#if os(iOS)
import SwiftUI
import SyncKit
import Testing
import UIKit
@testable import LocalMusic

/// Shows the screens of the app for iPhone and iPad with a small library, and
/// keeps pictures of them with the test results. `LocalMusicMacTests/WindowTests.swift` does the
/// same for the Mac app.
@MainActor
@Suite(.serialized)
struct ScreenTests {
    private func show(_ view: some View, _ sample: SampleLibrary, _ name: String, isDark: Bool = false, isWide: Bool = false,
                      scrollsToEnd: Bool = false) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // As if the device was on its side. A test can't turn it.
        if isWide { window.frame.size = CGSize(width: window.frame.height, height: window.frame.width) }
        window.overrideUserInterfaceStyle = isDark ? .dark : .light
        window.rootViewController = UIHostingController(rootView: view
            .environment(sample.library).environment(sample.player).environment(sample.sync))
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
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        Attachment.record(try #require(picture.pngData()), named: "\(name).png")
    }

    private func firstList(in view: UIView) -> UICollectionView? {
        (view as? UICollectionView) ?? view.subviews.lazy.compactMap { firstList(in: $0) }.first
    }

    /// An iPhone on its side has other size classes too. LocalMusicUITests
    /// turns the device.
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func tabs(_ page: MainTabs.Page) -> some View { MainTabs(page: page) { _ in } }

    @Test func library() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        try await show(tabs(.library), sample, "library")
        sample.showSong(3, at: 80)
        try await show(tabs(.library), sample, "library-playing")
        try await show(tabs(.library), sample, "library-end", scrollsToEnd: true)
        try await show(tabs(.library), sample, "library-dark", isDark: true)
        if isPad { try await show(tabs(.library), sample, "library-wide", isWide: true) }
    }

    @Test func nowPlaying() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        try await show(tabs(.nowPlaying), sample, "now-playing-empty")
        sample.showSong(4, at: 32)
        // The setting outlives the player.
        let wasShuffling = sample.player.shuffleEnabled
        defer { sample.player.shuffleEnabled = wasShuffling }
        sample.player.shuffleEnabled = true
        try await show(tabs(.nowPlaying), sample, "now-playing")
        try await show(tabs(.nowPlaying), sample, "now-playing-dark", isDark: true)
        if isPad { try await show(tabs(.nowPlaying), sample, "now-playing-wide", isWide: true) }
    }

    @Test func playlists() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        let playlist = try #require(sample.library.playlists.first)
        try await show(tabs(.playlists), sample, "playlists")
        try await show(NavigationStack { PlaylistDetailView(id: playlist.id) }, sample, "playlist")
        let sheet = Color.clear.sheet(isPresented: .constant(true)) { AddTracksSheet(id: playlist.id) }
        try await show(sheet, sample, "add-tracks")
    }

    @Test func welcome() async throws {
        let folder = try TestFolder(), vault = try folder.vault(), library = LibraryStore()
        await library.open { vault }
        let view = tabs(.library).environment(library)
        let sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        try await show(view, sample, "welcome")
    }

    @Test func settings() async throws {
        let folder = try TestFolder(), sample = try await SampleLibrary(folder, deviceName: UIDevice.current.model)
        let engine = try #require(sample.sync.engine)
        try await show(SettingsView(), sample, "settings")
        try await show(NavigationStack { SyncView() }, sample, "sync-off")
        try await show(NavigationStack { StartSyncView(engine: engine) }, sample, "sync-start")
        try await show(NavigationStack { JoinSyncView(engine: engine, hasLibrary: true) }, sample, "sync-join")
        try await engine.start(savedCode: RecoveryCode())
        await sample.sync.refresh()
        try await show(NavigationStack { SyncView() }, sample, "sync-on")
        try await show(NavigationStack { AddDeviceView(engine: engine) }, sample, "sync-add-device")
    }
}
#endif
