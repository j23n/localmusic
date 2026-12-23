import SwiftUI
import SyncKit

struct NowPlayingView: View {
    @Environment(AudioPlayerManager.self) private var player
    @Environment(LibraryStore.self) private var library
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var showLyrics = false
    @State private var lyrics: TrackLyrics?
    @State private var lyricsTrackID: EntityID?
    @State private var artworkColor = Color.gray
    @State private var isSeeking = false
    @State private var seekTarget = 0.0

    var body: some View {
        NavigationStack {
            if let track = player.currentTrack {
                nowPlayingContent(track: track)
                    .navigationTitle("Now Playing")
                    .navigationBarTitleDisplayMode(.inline)
                    .task(id: track.id) {
                        await loadAuxiliary(for: track)
                    }
            } else {
                VStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 100, height: 100)
                        Image(systemName: "play.circle")
                            .font(.system(size: 40))
                            .foregroundColor(Color.accentColor)
                    }
                    Text("Nothing Playing")
                        .font(.title2)
                        .fontWeight(.medium)
                    Text("Select a track from the Library to start playing.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .navigationTitle("Now Playing")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private var displayedTime: Double {
        isSeeking ? seekTarget : player.currentTime
    }

    /// Whether there's room for larger text, as on an iPad.
    private var isLarge: Bool { widthClass == .regular && heightClass == .regular }

    /// The artwork is above the controls, or beside them where the view is
    /// wider than high: an iPad or an iPhone on its side.
    private func nowPlayingContent(track: Track) -> some View {
        GeometryReader { geo in
            let width = geo.size.width, height = geo.size.height
            let isWide = width > height
            let artworkSize = isWide
                ? max(min(height - (isLarge ? 96 : 24), width * 0.42, 560), 0)
                : min(max(width - 48, 0), height * 0.45)
            let layout = isWide
                ? AnyLayout(HStackLayout(spacing: width * 0.04))
                : AnyLayout(VStackLayout(spacing: 28))

            ZStack {
                // Ambient background
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                artworkColor.opacity(0.5),
                                artworkColor.opacity(0.12),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .ignoresSafeArea()
                    .animation(.easeInOut(duration: 0.8), value: track.id)

                layout {
                    cover(track: track, size: artworkSize)
                    controls(track: track)
                        .frame(maxWidth: isWide ? 440 : 560)
                }
            }
            .frame(width: width, height: height)
        }
    }

    /// The artwork, which a tap turns over to the lyrics.
    private func cover(track: Track, size: CGFloat) -> some View {
        // Only show the flip affordance once the lyrics payload is loaded
        // and confirmed non-empty, so we don't promise content the disk
        // load might fail to deliver.
        let hasLoadedLyrics = lyrics?.isEmpty == false

        return ZStack {
            artworkView(track: track, size: size)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(.white.opacity(0.1), lineWidth: 1)
                )
                .opacity(showLyrics ? 0 : 1)
                .rotation3DEffect(.degrees(showLyrics ? 180 : 0), axis: (x: 0, y: 1, z: 0))

            lyricsView(track: track, size: size)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .opacity(showLyrics ? 1 : 0)
                .rotation3DEffect(.degrees(showLyrics ? 0 : -180), axis: (x: 0, y: 1, z: 0))
        }
        .shadow(color: artworkColor.opacity(0.45), radius: 28, x: 0, y: 12)
        .animation(.spring(response: 0.5), value: track.id)
        .onTapGesture {
            if hasLoadedLyrics {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                    showLyrics.toggle()
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if hasLoadedLyrics && !showLyrics {
                Image(systemName: "quote.opening")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                    .padding(10)
            }
        }
        .onChange(of: track.id) { _, _ in
            showLyrics = false
        }
    }

    private func controls(track: Track) -> some View {
        // An iPhone on its side.
        let isShort = heightClass == .compact

        return VStack(spacing: 0) {
            // Track info
            VStack(spacing: 4) {
                Text(track.title)
                    .font(isLarge ? .title : .title3)
                    .fontWeight(.bold)
                    .lineLimit(1)
                Text(track.artist)
                    .font(isLarge ? .title3 : .body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(track.album)
                    .font(isLarge ? .callout : .caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 24)

            Spacer().frame(height: isShort ? 12 : 28)

            // Seek slider
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { displayedTime },
                        set: { seekTarget = $0 }
                    ),
                    in: 0...max(player.duration, 1),
                    onEditingChanged: { editing in
                        if editing {
                            isSeeking = true
                            seekTarget = player.currentTime
                        } else {
                            player.seek(to: seekTarget)
                            isSeeking = false
                        }
                    }
                )
                .tint(.primary)

                HStack {
                    Text(formatTime(displayedTime))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Text("-\(formatTime(max(0, player.duration - displayedTime)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 24)

            Spacer().frame(height: isShort ? 8 : 24)

            // Transport controls
            HStack(spacing: 44) {
                Button { player.previous() } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 28))
                }
                .accessibilityLabel("Previous")

                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 44))
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(player.isDownloading ? 0 : 1)
                        .overlay { if player.isDownloading { ProgressView() } }
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .disabled(player.isDownloading)

                Button { player.next() } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 28))
                }
                .accessibilityLabel("Next")
            }
            .foregroundStyle(.primary)

            Spacer().frame(height: isShort ? 4 : 20)

            // Shuffle & Repeat
            HStack(spacing: 48) {
                Button { player.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .font(.body)
                        .foregroundStyle(player.shuffleEnabled ? Color.accentColor : .secondary)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(player.shuffleEnabled ? Color.accentColor.opacity(0.15) : .clear)
                        )
                        .contentShape(Circle())
                }
                .accessibilityLabel("Shuffle")
                .accessibilityAddTraits(player.shuffleEnabled ? .isSelected : [])

                Button { player.cycleRepeatMode() } label: {
                    Image(systemName: repeatIcon)
                        .font(.body)
                        .foregroundStyle(player.repeatMode != .off ? Color.accentColor : .secondary)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(player.repeatMode != .off ? Color.accentColor.opacity(0.15) : .clear)
                        )
                        .contentShape(Circle())
                }
                .accessibilityLabel("Repeat")
                .accessibilityAddTraits(player.repeatMode != .off ? .isSelected : [])
            }
        }
    }

    // MARK: - Artwork

    @ViewBuilder
    private func artworkView(track: Track, size: CGFloat) -> some View {
        ArtworkView(
            artwork: track.artwork,
            pointSize: size,
            fullResolution: true,
            placeholderIcon: "music.note"
        )
    }

    // MARK: - Lyrics

    @ViewBuilder
    private func lyricsView(track: Track, size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(.ultraThinMaterial)

            if let synced = lyrics?.synced, !synced.isEmpty {
                SyncedLyricsView(lines: synced, currentTime: player.currentTime)
                    .padding(20)
            } else if let unsynced = lyrics?.unsynced, !unsynced.isEmpty {
                ScrollView {
                    Text(unsynced)
                        .font(.body)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
            } else if track.hasLyrics {
                ProgressView()
            }
        }
    }

    private var repeatIcon: String {
        switch player.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds >= 0 else { return "0:00" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }

    // MARK: - Auxiliary loads (lyrics + artwork color)

    private func loadAuxiliary(for track: Track) async {
        // Lyrics
        if lyricsTrackID != track.id {
            lyrics = nil
            lyricsTrackID = track.id
            if track.hasLyrics {
                let loaded = await library.lyrics(for: track)
                if lyricsTrackID == track.id {
                    lyrics = loaded
                }
            }
        }

        var color: CGColor?
        if let artwork = track.artwork { color = await library.artwork?.averageColor(of: artwork) }
        if !Task.isCancelled { artworkColor = color.map { Color(cgColor: $0) } ?? .gray }
    }
}
