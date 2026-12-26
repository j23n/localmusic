import SwiftUI
import SyncKitUI

/// Settings › Sync: SyncKit's own page.
struct SyncPage: View {
    @Environment(SyncStore.self) private var sync
    @Environment(LibraryStore.self) private var library

    var body: some View {
        if let model = sync.model {
            SyncView(model: model, keeping: keeping)
        } else {
            ContentUnavailableView("Your library isn’t open", systemImage: SyncSummary.pageSymbol)
        }
    }

    /// Whether this device keeps every song, or fetches them when they're
    /// played.
    private var keeping: SyncKeepsFiles {
        let here = library.tracks.filter(library.isOnDevice)
        return SyncKeepsFiles("songs", keepsAll: Bindable(sync).keepsAllSongs, freeable: here.reduce(0) { $0 + Int64($1.audio.size) }) {
            try await sync.removeDownloads(of: here) > 0
        }
    }
}

/// What sync has to say above the songs: how much has arrived, or an offer to
/// turn it on. Nothing most of the time.
struct SyncNotices: View {
    @Environment(SyncStore.self) private var sync

    var body: some View {
        if let model = sync.model {
            VStack(spacing: 0) {
                SyncProgressView(model: model).padding(16)
                SyncOfferView(model: model).padding(16)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }
}
