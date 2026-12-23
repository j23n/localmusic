import SwiftUI
import SyncKit

struct PlayerBar: View {
    @Environment(AppModel.self) private var app
    @Environment(AudioPlayerManager.self) private var player

    var body: some View {
        HStack(spacing: 20) {
            song
                .frame(minWidth: 140, maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 2) {
                transport
                SeekBar()
            }
            .frame(minWidth: 280, idealWidth: 520, maxWidth: 520)
            .layoutPriority(1)
            volume
                .frame(minWidth: 110, maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .frame(height: 76)
        .background(.bar)
    }

    private var song: some View {
        Button { app.page = .nowPlaying } label: {
            HStack(spacing: 12) {
                ArtworkView(artwork: player.currentTrack?.artwork, pointSize: 48)
                    .frame(width: 48, height: 48)
                    .clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTrack?.title ?? "Nothing Playing").fontWeight(.semibold)
                    if let artist = player.currentTrack?.artist {
                        Text(artist).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Open Now Playing")
    }

    private var transport: some View {
        HStack(spacing: 10) {
            ModeButton(title: "Shuffle", symbol: "shuffle", isOn: player.shuffleEnabled) { player.toggleShuffle() }
            Group {
                Button("Previous", systemImage: "backward.end.fill") { player.previous() }
                    .frame(width: 30, height: 30)
                Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                    player.togglePlayPause()
                }
                .font(.title)
                .contentTransition(.symbolEffect(.replace))
                .opacity(player.isDownloading ? 0 : 1)
                .overlay { if player.isDownloading { ProgressView().controlSize(.small) } }
                .frame(width: 36, height: 36)
                Button("Next", systemImage: "forward.end.fill") { player.next() }
                    .frame(width: 30, height: 30)
            }
            .font(.title3)
            .disabled(player.currentTrack == nil)
            ModeButton(title: repeatTitle, symbol: player.repeatMode == .one ? "repeat.1" : "repeat", isOn: player.repeatMode != .off) {
                player.cycleRepeatMode()
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }

    private var repeatTitle: String {
        switch player.repeatMode {
        case .off: "Repeat: Off"
        case .all: "Repeat: All"
        case .one: "Repeat: One"
        }
    }

    private var volume: some View {
        @Bindable var player = player
        return HStack(spacing: 6) {
            Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .frame(width: 20)
                .accessibilityHidden(true)
            Slider(value: $player.volume, in: 0...1) { Text("Volume") }
                .labelsHidden()
                .controlSize(.small)
        }
        .foregroundStyle(.secondary)
        .frame(width: 130)
    }
}

/// Shuffle or repeat, which stay on.
private struct ModeButton: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 30, height: 30)
                .background(isOn ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .help(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A view of its own, because it changes twice a second.
private struct SeekBar: View {
    @Environment(AudioPlayerManager.self) private var player
    /// Where the person dragged to, until they let go.
    @State private var target: Double?

    var body: some View {
        let time = target ?? player.currentTime
        HStack(spacing: 9) {
            Text(SongTime.text(time)).frame(width: 46, alignment: .trailing)
            Slider(
                value: Binding(get: { min(time, max(player.duration, 1)) }, set: { target = $0 }),
                in: 0...max(player.duration, 1)
            ) {
                Text("Position")
            } onEditingChanged: { isEditing in
                guard !isEditing, let target else { return }
                player.seek(to: target)
                self.target = nil
            }
            .labelsHidden()
            .controlSize(.small)
            .disabled(player.currentTrack == nil)
            Text("-" + SongTime.text(player.duration - time)).frame(width: 46, alignment: .leading)
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
}
