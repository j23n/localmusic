import SwiftUI

struct MiniPlayerView: View {
    @Environment(AudioPlayerManager.self) private var player
    let onTap: () -> Void

    private var progress: Double {
        guard player.duration > 0 else { return 0 }
        return player.currentTime / player.duration
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkView(
                    artwork: player.currentTrack?.artwork,
                    pointSize: 48
                )
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTrack?.title ?? "")
                        .font(.callout)
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Text(player.currentTrack?.artist ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button { player.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.body)
                }
                .accessibilityLabel("Previous")

                Button {
                    player.togglePlayPause()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .contentTransition(.symbolEffect(.replace))
                        .opacity(player.isDownloading ? 0 : 1)
                        .overlay { if player.isDownloading { ProgressView() } }
                }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
                .disabled(player.isDownloading)
                .padding(.horizontal, 4)

                Button { player.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.body)
                }
                .accessibilityLabel("Next")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 8)

            // Progress bar
            GeometryReader { geo in
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: geo.size.width * progress, height: 2)
                    .animation(.linear(duration: 0.5), value: progress)
            }
            .frame(height: 2)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .background(.bar, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
        .frame(maxWidth: 640)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .padding(.horizontal, 12)
        .padding(.top, 16)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        // The list fades out behind it, down to the edge of the screen.
        .background {
            LinearGradient(
                stops: [
                    .init(color: Color.page.opacity(0), location: 0),
                    .init(color: Color.page, location: 0.35)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea(edges: [.horizontal, .bottom])
            .allowsHitTesting(false)
        }
    }
}
