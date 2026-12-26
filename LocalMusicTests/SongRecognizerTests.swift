import CoreGraphics
import Foundation
import Testing
@testable import LocalMusic

@MainActor
struct SongRecognizerTests {
    private nonisolated static let song = RecognizedSong(
        title: "Blue Hour", artist: "Mira Vale", artwork: URL(string: "https://example.com/cover.png")
    )

    private func recognizer(
        mayRecord: Bool = true, artwork: CGImage? = nil, _ listen: @escaping @Sendable () async -> SongListener.Answer
    ) -> SongRecognizer {
        SongRecognizer(player: AudioPlayerManager(), listener: SongListener(
            mayRecord: { mayRecord }, listen: listen, artwork: { _ in artwork }
        ))
    }

    @Test func listen_showsTheSongAndItsCover() async throws {
        let picture = try #require(CGImage.thumbnail(of: Fixtures.picture(), pixels: 50))
        let recognizer = recognizer(artwork: picture) { .song(Self.song) }
        await recognizer.listen()
        #expect(recognizer.state == .found(Self.song))
        #expect(recognizer.artwork === picture)
    }

    @Test func listen_showsTheSongWithoutItsCover() async {
        let recognizer = recognizer { .song(Self.song) }
        await recognizer.listen()
        #expect(recognizer.state == .found(Self.song))
        #expect(recognizer.artwork == nil)
    }

    @Test func listen_saysWhyThereIsNoSong() async {
        let unknown = recognizer { .noMatch }, offline = recognizer { .failed }
        await unknown.listen()
        await offline.listen()
        #expect(unknown.state == .noMatch)
        #expect(offline.state == .failed)
    }

    @Test func listen_needsTheMicrophone() async {
        let hasListened = Protected(false)
        let recognizer = recognizer(mayRecord: false) {
            hasListened.withLock { $0 = true }
            return .noMatch
        }
        await recognizer.listen()
        #expect(recognizer.state == .noMicrophone)
        #expect(!hasListened.withLock { $0 })
    }

    /// Closing the sheet cancels its task. What Shazam says after that doesn't
    /// count.
    @Test func listen_canceledShowsNothing() async {
        let isListening = Protected(false)
        let recognizer = recognizer {
            isListening.withLock { $0 = true }
            try? await Task.sleep(for: .seconds(60))
            return .song(Self.song)
        }
        let task = Task { await recognizer.listen() }
        for _ in 0..<500 where !isListening.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(10)) }
        task.cancel()
        await task.value
        #expect(recognizer.state == .listening)
    }

    /// The microphone would hear the app's own music.
    @Test func listen_pausesTheSongThatPlays() async throws {
        let folder = try TestFolder(), vault = try folder.vault()
        let file = try folder.file("tone.wav", wav(seconds: 20))
        let id = try MusicVault.trackID(forFileAt: file)
        let track = try #require(try await vault.addSong(id, fileAt: file, metadata: SongMetadata(title: "Tone"), artwork: SharedArtwork()))
        let player = AudioPlayerManager()
        player.use(vault.engine, artwork: nil)
        player.play(track: track, queue: [track], startIndex: 0)
        for _ in 0..<500 where !player.isPlaying { try await Task.sleep(for: .milliseconds(20)) }
        try #require(player.isPlaying)

        let recognizer = SongRecognizer(player: player, listener: SongListener(
            mayRecord: { true },
            listen: { await player.isPlaying ? .failed : .noMatch },
            artwork: { _ in nil }
        ))
        await recognizer.listen()
        #expect(recognizer.state == .noMatch)
        #expect(player.isPlaying)
        player.pause()
    }

    @Test func track_ignoresCaseAndAccents() {
        let tracks = [
            Fixtures.track(title: "Blue Hour", artist: "Someone Else"), Fixtures.track(title: "BLUE HOUR", artist: "Mïra Vale")
        ]
        #expect(Self.song.track(in: tracks) == tracks[1])
        #expect(Self.song.track(in: [tracks[0]]) == nil)
    }
}
