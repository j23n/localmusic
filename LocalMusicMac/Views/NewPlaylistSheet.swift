import SwiftUI

/// Asks for the name of a new playlist.
struct NewPlaylistPrompt: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        @Bindable var app = app
        content.sheet(isPresented: $app.newPlaylistSongs.isSet()) { NewPlaylistSheet() }
    }
}

struct NewPlaylistSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private var canCreate: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            TextField("Name", text: $name, prompt: Text("Playlist name"))
                .onSubmit(create)
        }
        .formStyle(.grouped)
        .navigationTitle("New Playlist")
        .frame(width: 360)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Create", action: create).disabled(!canCreate) }
        }
    }

    private func create() {
        guard canCreate else { return }
        app.createPlaylist(name: name)
        dismiss()
    }
}
