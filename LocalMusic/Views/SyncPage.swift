import SwiftUI
import SyncKitUI

/// Settings › Sync: SyncKit's own page, with what LocalMusic adds to it.
struct SyncPage: View {
    @Environment(SyncStore.self) private var sync

    var body: some View {
        if let model = sync.model {
            SyncView(model: model, options: { SongsHereSection() })
        } else {
            ContentUnavailableView("Your library isn’t open", systemImage: "icloud.slash")
        }
    }
}

/// Whether this device keeps every song, or fetches them when they're played.
private struct SongsHereSection: View {
    @Environment(SyncStore.self) private var sync
    @Environment(LibraryStore.self) private var library
    @State private var isRemovingDownloads = false

    var body: some View {
        @Bindable var sync = sync
        Section("Songs") {
            Toggle(isOn: $sync.keepsAllSongs) {
                Text("Keep every song on \(Device.this)")
                Text("When off, songs from other devices download when you play them.")
            }
            if !sync.keepsAllSongs {
                ActionRow("Downloaded songs", "Songs that haven't synced yet stay on \(Device.this).", button: "Remove Downloads") {
                    isRemovingDownloads = true
                    Task {
                        await sync.removeDownloads(of: library.tracks)
                        isRemovingDownloads = false
                    }
                }
                .disabled(isRemovingDownloads)
            }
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
                SyncOfferView(model: model).padding(model.offersSync ? 16 : 0)
            }
            // A Mac asks the page for its smallest size. Without a width, the
            // card's text answers with one word a line, and the page gets
            // higher than the window.
            .frame(minWidth: 280, maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }
}
