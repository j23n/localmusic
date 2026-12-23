import AVFoundation
import SyncKit
import Testing
@testable import LocalMusic

struct SongAssetLoaderTests {

    /// AVFoundation reads the encrypted copy as if it were the file.
    @Test func asset_decodesEverySample() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        // Longer than one part, so it's read in several.
        let file = try folder.file("tone.wav", wav(seconds: 80))
        let id = try MusicVault.trackID(forFileAt: file)
        let track = try #require(try await vault.addSong(id, fileAt: file, metadata: SongMetadata(title: "Tone"), artwork: SharedArtwork()))
        #expect(track.audio.size > 1 << 20)

        let loader = SongAssetLoader(engine: vault.engine, track: track)
        let asset = try #require(loader.asset())
        #expect(try await asset.load(.duration).seconds.rounded() == 80)
        #expect(try await asset.load(.isPlayable))
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        withExtendedLifetime(loader) {}
    }

    @Test @MainActor func player_becomesReadyAndPlays() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let file = try folder.file("tone.wav", wav(seconds: 5))
        let id = try MusicVault.trackID(forFileAt: file)
        let track = try #require(try await vault.addSong(id, fileAt: file, metadata: SongMetadata(title: "Tone"), artwork: SharedArtwork()))
        let player = AudioPlayerManager()
        player.use(vault.engine, artwork: nil)
        player.play(track: track, queue: [track], startIndex: 0)
        for _ in 0..<500 where !player.isPlaying { try await Task.sleep(for: .milliseconds(20)) }
        #expect(player.isPlaying)
        #expect(player.currentTrack == track)
        player.pause()
    }
}
