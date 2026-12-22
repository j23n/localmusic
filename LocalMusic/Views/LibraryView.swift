import SwiftUI

struct LibraryView: View {
    // Intentionally does NOT observe `AudioPlayerManager`: that would force
    // a body re-render on every 0.5 s playback tick. Per-row playback state
    // is read inside `TrackRowButton`, where the cost is bounded.
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    /// Tries to open the library again, or with `true` deletes this device's
    /// copy first.
    let onRetry: (_ startingOver: Bool) async -> Void
    @State private var showSettings = false
    @State private var showSync = false
    @State private var showFolderPicker = false
    @State private var searchDraft = ""
    @AppStorage("crashReportingEnabled") private var crashReportingEnabled = false
    private let crashService = CrashDiagnosticsService.shared

    var body: some View {
        NavigationStack {
            Group {
                switch library.status {
                case .opening:
                    ProgressView()
                case .failed(let message, let isUnreadable):
                    LibraryFailedView(message: message, isUnreadable: isUnreadable, onRetry: onRetry)
                case .ready:
                    if !library.tracks.isEmpty {
                        trackListView
                    } else if library.isImporting {
                        importingView
                    } else if sync.phase == .catchingUp {
                        catchingUpView
                    } else {
                        onboardingView
                    }
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    sortMenu
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gear")
                            .overlay(alignment: .topTrailing) {
                                if !sync.warnings.isEmpty || crashReportingEnabled && crashService.hasPendingCrash {
                                    Circle()
                                        .fill(Color.red)
                                        .frame(width: 8, height: 8)
                                        .offset(x: 4, y: -4)
                                }
                            }
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .searchable(text: $searchDraft, prompt: "Search by title, artist, or album")
            .onChange(of: searchDraft) { _, newValue in
                library.searchText = newValue
            }
            .refreshable {
                await sync.sync()
            }
        }
        .sheet(isPresented: $showSync) {
            NavigationStack {
                SyncView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showSync = false }
                        }
                    }
            }
        }
    }

    // MARK: - Subviews

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: Binding(
                get: { library.sortOption },
                set: { library.sortOption = $0 }
            )) {
                ForEach(LibraryStore.SortOption.allCases) { option in
                    Label(option.label, systemImage: option.icon).tag(option)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("Sort")
    }

    private var onboardingView: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "music.note.house")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text("Welcome to LocalMusic")
                .font(.title2.bold())

            Text("Import a folder with your audio files, or get the library from another of your devices.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 32)

            VStack(spacing: 12) {
                if let folder = library.musicFolder {
                    Button {
                        Task { await library.importAgain() }
                    } label: {
                        Label("Import “\(folder.lastPathComponent)”", systemImage: "square.and.arrow.down")
                            .font(.headline)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Choose Another Folder") { showFolderPicker = true }
                        .buttonStyle(.bordered)
                } else {
                    Button {
                        showFolderPicker = true
                    } label: {
                        Label("Choose Folder", systemImage: "folder")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button("Sync with Another Device") { showSync = true }
                    .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.horizontal, 48)

            if let summary = library.importSummary {
                Text(ImportText.summary(summary))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .sheet(isPresented: $showFolderPicker) {
            DocumentPicker { library.importSongs(from: $0) }
        }
    }

    private var importingView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(ImportText.progress(library.importProgress))
                .monospacedDigit()
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var catchingUpView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Getting your library…")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var trackListView: some View {
        let sections = library.sections
        let total = library.displayTracks.count
        List {
            if let progress = library.importProgress, progress.total > 0 {
                Section {
                    HStack {
                        ProgressView(value: Double(progress.completed),
                                     total: Double(max(progress.total, 1)))
                        Text("\(progress.completed)/\(progress.total)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .listRowSeparator(.hidden)
            }

            if total == 0 {
                Section {
                    Text(library.searchText.isEmpty
                         ? "No tracks."
                         : "No matches for “\(library.searchText)”")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 30)
                }
                .listRowSeparator(.hidden)
            } else {
                Section {
                    Text("\(total) track\(total == 1 ? "" : "s")")
                        .font(.caption)
                        .fontWeight(.medium)
                        .textCase(.uppercase)
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                }
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))

                ForEach(sections, id: \.title) { section in
                    Section {
                        ForEach(section.tracks) { track in
                            TrackRowButton(track: track)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        }
                    } header: {
                        Text(section.title)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(.primary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, 80, for: .scrollContent)
    }
}

// MARK: - Row helpers

/// Wraps a `TrackRow` with the play action and the song's context menu.
/// Pulled out so SwiftUI doesn't re-evaluate the entire `LibraryView` body
/// each time `player.currentTrack` ticks.
private struct TrackRowButton: View {
    let track: Track
    @Environment(LibraryStore.self) private var library
    @Environment(AudioPlayerManager.self) private var player
    @Environment(SyncStore.self) private var sync
    @State private var isConfirmingDelete = false

    var body: some View {
        Button {
            let queue = library.displayTracks
            if let idx = queue.firstIndex(where: { $0.id == track.id }) {
                player.play(track: track, queue: queue, startIndex: idx)
            }
        } label: {
            TrackRow(track: track,
                     isCurrent: player.currentTrack?.id == track.id,
                     isActivelyPlaying: player.isPlaying && player.currentTrack?.id == track.id)
        }
        .contextMenu {
            if !library.playlists.isEmpty {
                Menu("Add to Playlist") {
                    ForEach(library.playlists) { playlist in
                        Button(playlist.name) {
                            library.add([track.id], to: playlist.id)
                        }
                    }
                }
            }
            if library.isOnDevice(track) {
                Button {
                    Task { await share() }
                } label: {
                    Label("Share Song", systemImage: "square.and.arrow.up")
                }
                if sync.phase == .on, !sync.keepsAllSongs {
                    Button {
                        Task { await removeDownload() }
                    } label: {
                        Label("Remove Download", systemImage: "xmark.circle")
                    }
                }
            }
            Button(role: .destructive) {
                isConfirmingDelete = true
            } label: {
                Label("Delete Song", systemImage: "trash")
            }
        }
        .confirmationDialog("Delete “\(track.title)”?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Song", role: .destructive) { library.deleteSongs([track.id]) }
        } message: {
            Text(sync.phase == .off
                 ? "It's also removed from your playlists. The file you imported stays where it is."
                 : "It's deleted on all your devices and removed from your playlists. The file you imported stays where it is.")
        }
    }

    private func share() async {
        guard let engine = library.vault?.engine else { return }
        do {
            ShareSheet.present(items: [try await SharedSong.export(track, from: engine)])
        } catch {
            library.errorMessage = SyncMessage.text(for: error)
        }
    }

    private func removeDownload() async {
        if await sync.removeDownloads(of: [track]) == 0 {
            library.errorMessage = "This song can't be removed from this device until it's safe in the sync folder and another device knows about it."
        }
    }
}

// MARK: - Track Row

struct TrackRow: View {
    let track: Track
    @Environment(LibraryStore.self) private var library
    var isCurrent: Bool = false
    var isActivelyPlaying: Bool = false

    init(track: Track, isCurrent: Bool = false, isActivelyPlaying: Bool = false) {
        self.track = track
        self.isCurrent = isCurrent
        self.isActivelyPlaying = isActivelyPlaying
    }

    /// Compatibility for call sites not yet updated.
    init(track: Track, isPlaying: Bool) {
        self.track = track
        self.isCurrent = isPlaying
        self.isActivelyPlaying = isPlaying
    }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                ArtworkView(artwork: track.artwork, pointSize: 52)
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                if isCurrent {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.black.opacity(0.4))
                        .frame(width: 52, height: 52)
                    if isActivelyPlaying {
                        NowPlayingBars()
                            .frame(width: 16, height: 14)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .foregroundColor(isCurrent ? Color.accentColor : .primary)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if !library.isOnDevice(track) {
                Image(systemName: "icloud.and.arrow.down")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Not on this device")
            }

            Text(formatDuration(track.duration))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
    }

    private func formatDuration(_ seconds: Double) -> String {
        guard seconds > 0 else { return "0:00" }
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Library that doesn't open

private struct LibraryFailedView: View {
    let message: String
    let isUnreadable: Bool
    let onRetry: (_ startingOver: Bool) async -> Void
    @State private var isConfirming = false

    var body: some View {
        ContentUnavailableView {
            Label("Library Can't Be Opened", systemImage: "lock.trianglebadge.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await onRetry(false) } }
                .buttonStyle(.borderedProminent)
            if isUnreadable {
                Button("Start Over", role: .destructive) { isConfirming = true }
            }
        }
        .confirmationDialog("Delete this device's copy?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Delete and Start Over", role: .destructive) { Task { await onRetry(true) } }
        } message: {
            Text("Songs and changes that hadn't synced are lost. Then import your folder again, or add this device to your synced library.")
        }
    }
}

// MARK: - Import text

enum ImportText {
    static func progress(_ progress: FolderImporter.Progress?) -> String {
        guard let progress, progress.total > 0 else { return "Looking for songs…" }
        return "Importing \(progress.completed) of \(progress.total)…"
    }

    static func summary(_ summary: FolderImporter.Summary) -> String {
        var parts: [String] = []
        if summary.added > 0 { parts.append("\(count(summary.added, "song")) added") }
        if summary.alreadyThere > 0 { parts.append("\(summary.alreadyThere) already in the library") }
        if summary.playlists > 0 { parts.append("\(count(summary.playlists, "playlist")) added") }
        if summary.missingInPlaylists > 0 { parts.append("\(count(summary.missingInPlaylists, "playlist entry", "playlist entries")) without a file left out") }
        if summary.failed > 0 { parts.append("\(count(summary.failed, "file")) couldn't be read") }
        return parts.isEmpty ? "No audio files found." : parts.joined(separator: ", ") + "."
    }

    private static func count(_ number: Int, _ one: String, _ many: String? = nil) -> String {
        "\(number) \(number == 1 ? one : many ?? one + "s")"
    }
}

// MARK: - Now Playing Bars Animation

struct NowPlayingBars: View {
    @State private var animating = false

    var body: some View {
        HStack(spacing: 2) {
            bar(delay: 0.0)
            bar(delay: 0.2)
            bar(delay: 0.4)
        }
        .onAppear { animating = true }
    }

    private func bar(delay: Double) -> some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(.white)
            .frame(width: 3)
            .scaleEffect(y: animating ? 1.0 : 0.3, anchor: .bottom)
            .animation(
                .easeInOut(duration: 0.5)
                .repeatForever(autoreverses: true)
                .delay(delay),
                value: animating
            )
    }
}
