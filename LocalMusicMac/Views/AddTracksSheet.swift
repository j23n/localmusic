import SwiftUI
import SyncKit

struct AddTracksSheet: View {
    let id: EntityID
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var tracks: [Track] = []
    @State private var chosen: Set<EntityID> = []

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $query, prompt: Text("Title, artist, or album"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
                .padding()
            Divider()
            List(tracks) { track in
                Toggle(isOn: Binding(
                    get: { chosen.contains(track.id) },
                    set: { if $0 { chosen.insert(track.id) } else { chosen.remove(track.id) } }
                )) {
                    HStack(spacing: 10) {
                        ArtworkView(artwork: track.artwork, pointSize: 32)
                            .frame(width: 32, height: 32)
                            .clipShape(.rect(cornerRadius: 6))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title).fontWeight(.medium)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer()
                        Text(SongTime.text(track.duration)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .toggleStyle(.checkbox)
                .environment(library)
            }
            .overlay { if tracks.isEmpty, !query.isEmpty { ContentUnavailableView.search(text: query) } }
        }
        .task(id: query) { tracks = library.searchTracks(query: query).byTitle }
        .frame(width: 520, height: 420)
        .navigationTitle("Add Tracks")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(chosen.isEmpty ? "Add" : "Add \(chosen.count)") {
                    library.add(library.tracks.filter { chosen.contains($0.id) }.byTitle.map(\.id), to: id)
                    dismiss()
                }
                .disabled(chosen.isEmpty)
            }
        }
    }
}
