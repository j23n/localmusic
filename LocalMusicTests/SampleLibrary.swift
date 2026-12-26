import CoreGraphics
import Foundation
import SyncKit
import SyncKitUI
import Testing
@testable import LocalMusic

/// Eight songs with artwork and lyrics, and three playlists, for pictures of
/// the apps. The audio can't be played.
@MainActor
struct SampleLibrary {
    private struct Color {
        let red: CGFloat, green: CGFloat, blue: CGFloat
    }

    private struct Song {
        let title: String, artist: String, album: String, duration: Double, color: Color
    }

    private static let blue = Color(red: 0.26, green: 0.46, blue: 0.75), brown = Color(red: 0.75, green: 0.49, blue: 0.26)
    private static let green = Color(red: 0.27, green: 0.62, blue: 0.33), purple = Color(red: 0.64, green: 0.27, blue: 0.75)
    private static let songs = [
        Song(title: "Blue Hour", artist: "Mira Vale", album: "Northern Light", duration: 221, color: blue),
        Song(title: "Carousel", artist: "The Paper Kites Club", album: "Fairground", duration: 187, color: brown),
        Song(title: "Driftwood", artist: "Mira Vale", album: "Northern Light", duration: 254, color: blue),
        Song(title: "Echo Park", artist: "Sunday Radio", album: "Long Way Home", duration: 203, color: green),
        Song(title: "Falling Slow", artist: "Ines Okoro", album: "Rooms", duration: 312, color: purple),
        Song(title: "Golden Mile", artist: "Sunday Radio", album: "Long Way Home", duration: 176, color: green),
        Song(title: "Harbor", artist: "Ines Okoro", album: "Rooms", duration: 3765, color: purple),
        Song(title: "Kite Weather", artist: "The Paper Kites Club", album: "Fairground", duration: 198, color: brown)
    ]

    let library = LibraryStore()
    let player = AudioPlayerManager()
    let sync: SyncStore
    /// What the windows remember, apart from the app's own.
    let defaults: UserDefaults

    /// - Parameters:
    ///   - hasCloud: whether something stands in for iCloud. Otherwise it's as
    ///     in a build that isn't signed for it.
    ///   - offersSync: whether the offer to turn on sync is above the songs.
    ///     Otherwise it's as after Not Now.
    init(_ folder: TestFolder, deviceName: String, hasCloud: Bool = true, offersSync: Bool = false) async throws {
        defaults = try #require(UserDefaults(suiteName: "SampleLibrary-\(UUID().uuidString)"))
        // SyncKit's own key.
        if !offersSync { defaults.set(Date(), forKey: "SyncKitUI.notNow") }
        let places = folder.places(defaults, hasCloud: hasCloud)
        let vault = try folder.vault(deviceName, places, kind: SyncText.deviceKind), shared = SharedArtwork()
        var ids: [EntityID] = []
        for song in Self.songs {
            let file = try folder.file("import/\(song.title).mp3", Data(song.title.utf8))
            var metadata = SongMetadata(title: song.title)
            (metadata.artist, metadata.album, metadata.duration) = (song.artist, song.album, song.duration)
            metadata.artwork = try Self.artwork(song.color)
            metadata.lyrics = TrackLyrics(synced: (0..<12).map { SyncedLyricLine(timestamp: Double($0) * 5, text: "Line \($0 + 1) of \(song.title)") })
            let id = try MusicVault.trackID(forFileAt: file)
            _ = try await vault.addSong(id, fileAt: file, metadata: metadata, artwork: shared)
            ids.append(id)
        }
        sync = SyncStore(places: places, defaults: defaults)
        await library.open { vault }
        library.sortOption = .title
        player.use(vault.engine, artwork: library.artwork)
        await sync.start(library)
        for (name, songs) in [("Morning Coffee", [0, 1, 3, 4, 7]), ("Night Drive", [2, 6]), ("Running", [5, 3, 1, 0])] {
            let playlist = try #require(library.createPlaylist(name: name))
            library.add(songs.map { ids[$0] }, to: playlist.id)
        }
        await library._testWaitForEdits()
        await library._testWaitForApply()
        try await sync.syncAlone()
    }

    /// Turns on sync, without the screens.
    func turnOnSync() async throws {
        try await #require(library.vault).engine.start(savedCode: RecoveryCode())
        try await sync.syncAlone()
    }

    /// Turns on sync through a folder that the person picked.
    func turnOnSync(through picked: URL) async throws {
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        try sync.places.tryFolder(picked)
        try sync.places.makeFolder()
        try await turnOnSync()
        sync.places.keep()
        await sync.model?.sync()
    }

    /// Deletes a playlist that another device changes before it knows, so that
    /// it comes back. Sync has to be on.
    func returnPlaylist(_ folder: TestFolder) async throws {
        let vault = try #require(library.vault), other = try folder.vault("Phone")
        try await pair(other, with: vault)
        _ = try await other.engine.sync()
        let playlist = try #require(library.playlists.first)
        library.deletePlaylists([playlist.id])
        await library._testWaitForEdits()
        _ = try await vault.engine.sync()
        try await other.add(playlist.newEntries(for: [library.displayTracks[2].id]), to: playlist.id)
        _ = try await other.engine.sync()
        try await sync.syncAlone()
        try #require(sync.questions == 1)
    }

    /// Hears a song of the library, or gives another answer.
    static func listener(mayRecord: Bool = true, _ answer: SongListener.Answer? = nil) throws -> SongListener {
        let song = songs[0], cover = try CGImage.thumbnail(of: artwork(song.color), pixels: 600)
        let found = SongListener.Answer.song(RecognizedSong(
            title: song.title, artist: song.artist, artwork: URL(string: "https://example.com/cover.png"),
            appleMusic: URL(string: "https://music.apple.com")
        ))
        return SongListener(mayRecord: { mayRecord }, listen: { answer ?? found }, artwork: { _ in cover })
    }

    /// Never gets an answer.
    static let endlessListener = SongListener(
        mayRecord: { true },
        listen: {
            try? await Task.sleep(for: .seconds(600))
            return .noMatch
        },
        artwork: { _ in nil }
    )

    /// Puts a song into the player, without its audio.
    func showSong(_ index: Int, at time: Double) {
        let track = library.displayTracks[index]
        (player.currentTrack, player.duration, player.currentTime) = (track, track.duration, time)
    }

    private static func artwork(_ color: Color) throws -> Data {
        try Fixtures.picture(width: 600, height: 600) { context in
            context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 0.35)
            context.fillEllipse(in: CGRect(x: 150, y: 150, width: 300, height: 300))
        }
    }
}
