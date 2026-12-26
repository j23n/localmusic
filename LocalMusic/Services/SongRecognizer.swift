import CoreGraphics
import Observation

/// Finds out which song is playing nearby.
@Observable
@MainActor
final class SongRecognizer {
    enum State: Equatable {
        case listening
        case found(RecognizedSong)
        case noMatch
        /// The person doesn't let the app use the microphone.
        case noMicrophone
        /// Shazam can't be reached.
        case failed
    }

    private(set) var state = State.listening
    /// The cover of the song that was found, once it's here.
    private(set) var artwork: CGImage?

    @ObservationIgnored private let player: AudioPlayerManager
    @ObservationIgnored private let listener: SongListener
    /// More than one for a moment, when a canceled one is still ending.
    @ObservationIgnored private var recordings = 0

    init(player: AudioPlayerManager, listener: SongListener = .shazam) {
        (self.player, self.listener) = (player, listener)
    }

    /// Listens once. Canceling the task turns off the microphone.
    func listen() async {
        (state, artwork) = (.listening, nil)
        let mayRecord = await listener.mayRecord()
        guard !Task.isCancelled else { return }
        guard mayRecord else {
            state = .noMicrophone
            return
        }

        if recordings == 0 { player.startListening() }
        recordings += 1
        let answer = await listener.listen()
        recordings -= 1
        if recordings == 0 { player.stopListening() }
        guard !Task.isCancelled else { return }

        switch answer {
        case .noMatch: state = .noMatch
        case .failed: state = .failed
        case .song(let song):
            state = .found(song)
            guard let url = song.artwork else { return }
            let image = await listener.artwork(url)
            if !Task.isCancelled { artwork = image }
        }
    }
}
