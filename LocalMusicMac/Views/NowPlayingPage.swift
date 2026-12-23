import SwiftUI
import SyncKit

struct NowPlayingPage: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @State private var lyrics: TrackLyrics?
    @State private var color = Color.gray

    var body: some View {
        Group {
            if let track = player.currentTrack {
                page(track)
                    .task(id: track.id) { await load(track) }
            } else {
                ContentUnavailableView(
                    "Nothing Playing", systemImage: "play.circle",
                    description: Text("Double-click a track in your library to play it.")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Now Playing")
    }

    private func page(_ track: Track) -> some View {
        GeometryReader { geometry in
            let hasLyrics = lyrics?.isEmpty == false
            let width = geometry.size.width, height = geometry.size.height
            let margin = max(32, width * 0.06)
            let side = max(120, min(400, height - 170, hasLyrics ? width * 0.4 : width - 2 * margin))
            HStack(spacing: margin) {
                VStack(alignment: hasLyrics ? .leading : .center, spacing: 22) {
                    ArtworkView(artwork: track.artwork, pointSize: side, fullResolution: true)
                        .frame(width: side, height: side)
                        .clipShape(.rect(cornerRadius: 14))
                        .shadow(color: color.opacity(0.45), radius: 24, y: 14)
                    VStack(alignment: hasLyrics ? .leading : .center, spacing: 4) {
                        Text(track.title).font(.title.bold())
                        Text(track.artist).font(.title3)
                        Text(track.album).foregroundStyle(.secondary)
                    }
                    .lineLimit(2)
                    .multilineTextAlignment(hasLyrics ? .leading : .center)
                }
                .frame(width: side)
                if hasLyrics {
                    lyricsView(height: height * 0.88)
                        .frame(maxWidth: 440)
                        .frame(height: height * 0.88)
                }
            }
            .padding(.horizontal, margin)
            .frame(width: width, height: height)
        }
        .background {
            LinearGradient(
                stops: [
                    .init(color: color.opacity(0.5), location: 0),
                    .init(color: color.opacity(0.14), location: 0.6),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.8), value: color)
        }
    }

    @ViewBuilder
    private func lyricsView(height: CGFloat) -> some View {
        let fade = LinearGradient(
            stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                .init(color: .black, location: 0.8), .init(color: .clear, location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
        if let synced = lyrics?.synced, !synced.isEmpty {
            FollowingLyrics(lines: synced, height: height).mask(fade)
        } else if let text = lyrics?.unsynced {
            ScrollView {
                Text(text)
                    .font(.title3)
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentMargins(.vertical, height * 0.16, for: .scrollContent)
            .mask(fade)
        }
    }

    private func load(_ track: Track) async {
        lyrics = nil
        if track.hasLyrics {
            let loaded = await library.lyrics(for: track)
            if Task.isCancelled { return }
            lyrics = loaded
        }
        var average: CGColor?
        if let artwork = track.artwork { average = await library.artwork?.averageColor(of: artwork) }
        if !Task.isCancelled { color = average.map { Color(cgColor: $0) } ?? .gray }
    }
}

/// A view of its own, because the time changes twice a second.
private struct FollowingLyrics: View {
    let lines: [SyncedLyricLine]
    let height: CGFloat
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        SyncedLyricsView(lines: lines, currentTime: player.currentTime, font: .title2, lineSpacing: 18, verticalMargin: height * 0.45)
    }
}
