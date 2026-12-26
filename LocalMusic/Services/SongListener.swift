import AVFAudio
import CoreGraphics
import Foundation
import ShazamKit

/// What `SongRecognizer` needs from the system: the microphone, Shazam and a
/// song's cover. Tests bring their own.
struct SongListener: Sendable {
    enum Answer: Equatable, Sendable {
        case song(RecognizedSong)
        case noMatch
        case failed
    }

    /// Whether the app may use the microphone. Asks the person the first time.
    var mayRecord: @Sendable () async -> Bool
    /// Records until Shazam has an answer, or the task is canceled.
    var listen: @Sendable () async -> Answer
    var artwork: @Sendable (URL) async -> CGImage?
}

extension SongListener {
    static let shazam = SongListener(
        mayRecord: { await AVAudioApplication.requestRecordPermission() },
        listen: { await askShazam() },
        artwork: { await download($0) }
    )

    private static func askShazam() async -> Answer {
        let session = SHManagedSession()
        return await withTaskCancellationHandler {
            let result = await session.result()
            if case .match(let match) = result, let item = match.mediaItems.first, let title = item.title {
                return .song(RecognizedSong(
                    title: title, artist: item.artist ?? "", artwork: item.artworkURL, appleMusic: item.appleMusicURL
                ))
            }
            if case .error(let error, _) = result {
                if !Task.isCancelled { Log.recognition.error("Shazam didn't answer: \(error)") }
                return .failed
            }
            return .noMatch
        } onCancel: {
            session.cancel()
        }
    }

    /// Keeps nothing on the disk.
    private static let downloads = URLSession(configuration: .ephemeral)

    private static func download(_ url: URL) async -> CGImage? {
        do {
            let (data, _) = try await downloads.data(from: url)
            return CGImage.thumbnail(of: data, pixels: 800)
        } catch {
            if !Task.isCancelled { Log.recognition.debug("The cover isn't available: \(error.localizedDescription)") }
            return nil
        }
    }
}
