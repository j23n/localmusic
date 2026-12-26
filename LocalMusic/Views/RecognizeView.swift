import SwiftUI

/// Listens to the music nearby and says which song it is.
struct RecognizeView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    /// Goes up to listen again.
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            // Scrolls when the text is large, or the window small.
            ViewThatFits(in: .vertical) {
                page
                ScrollView { page }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Recognize Music")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .pageSheetSize()
        .task(id: attempt) { await app.recognizer.listen() }
    }

    private var page: some View {
        VStack(spacing: 14) {
            switch app.recognizer.state {
            case .listening: listening
            case .found(let song): found(song)
            case .noMatch:
                message("No Match", "waveform.slash", "Move closer to the music, or try another part of the song.") { listenAgain }
            case .noMicrophone:
                message("No Microphone", "mic.slash", "Let LocalMusic use the microphone in the system's settings to recognize songs.") {
                    if let url = SystemSettings.microphone { Link("Open Settings", destination: url) }
                }
            case .failed:
                message("Couldn't Reach Shazam", "wifi.exclamationmark", "Recognizing a song needs an internet connection.") { listenAgain }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
        .padding(24)
    }

    @ViewBuilder
    private var listening: some View {
        Image(systemName: "waveform")
            .font(.system(size: 72))
            .foregroundStyle(Color.accentColor)
            .symbolEffect(.variableColor.iterative, options: .repeating)
            .frame(height: 120)
            .accessibilityHidden(true)
        Text("Listening…").font(.title.bold())
        Text("Keep \(Device.this) near the music.").font(.title3).foregroundStyle(.secondary)
        Text("Shazam gets a fingerprint of the sound, not the recording.").font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func found(_ song: RecognizedSong) -> some View {
        cover
        VStack(spacing: 4) {
            Text(song.title).font(.title2.bold())
            Text(song.artist).font(.title3).foregroundStyle(.secondary)
        }
        VStack(spacing: 10) {
            if let track = song.track(in: library.tracks) {
                Button { play(track) } label: { wide("Play from Your Library") }
                    .buttonStyle(.borderedProminent)
            }
            if let url = song.appleMusic {
                Link(destination: url) { wide("Open in Apple Music") }.buttonStyle(.bordered)
            }
            Button { attempt += 1 } label: { wide("Listen Again") }.buttonStyle(.bordered)
        }
        .controlSize(.large)
        .frame(maxWidth: 280)
        Text("Recognized by Shazam").font(.footnote).foregroundStyle(.secondary)
    }

    private var cover: some View {
        ZStack {
            Color(white: 0.85).opacity(0.5)
            if let artwork = app.recognizer.artwork {
                Image(decorative: artwork, scale: 1).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(Color(white: 0.55))
            }
        }
        .frame(width: 220, height: 220)
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityHidden(true)
    }

    private var listenAgain: some View {
        Button("Listen Again") { attempt += 1 }
    }

    private func message(_ title: String, _ symbol: String, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(text)
        } actions: {
            action().buttonStyle(.borderedProminent)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func wide(_ title: String) -> some View {
        Text(title).lineLimit(1).frame(maxWidth: .infinity)
    }

    private func play(_ track: Track) {
        let shown = library.displayTracks
        if let index = shown.firstIndex(where: { $0.id == track.id }) {
            app.play(index, of: shown)
        } else {
            app.play(0, of: [track])
        }
        dismiss()
    }
}

/// Opens `RecognizeView`.
struct RecognizeButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button("Recognize Music", systemImage: "waveform.badge.magnifyingglass") { app.isRecognizing = true }
            .help("Find out which song is playing nearby")
    }
}
