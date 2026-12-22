import AppKit
import SwiftUI
import SyncKit

/// What the window shows until there are songs.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var isJoining = false

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 128, height: 128)
                .accessibilityHidden(true)
            if library.isImporting {
                importing
            } else if sync.phase == .catchingUp {
                Text("Getting Your Library").font(.title.bold())
                ProgressView().controlSize(.small)
            } else {
                welcome
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 440)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $isJoining) {
            if let engine = sync.engine { JoinSheet(engine: engine, hasLibrary: false) }
        }
    }

    @ViewBuilder
    private var welcome: some View {
        Text("Welcome to LocalMusic").font(.title.bold())
        Text("Import a folder of audio files to get started. LocalMusic keeps its own encrypted copy, ready to sync to your other devices.")
            .font(.title3)
            .foregroundStyle(.secondary)
        VStack(spacing: 10) {
            Button { app.isPickingImport = true } label: {
                Text("Import a Folder…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            if sync.phase == .off {
                Button { isJoining = true } label: {
                    Text("Join Your Other Devices…").frame(maxWidth: .infinity)
                }
            }
        }
        .controlSize(.large)
        .frame(width: 260)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var importing: some View {
        Text("Importing Your Songs").font(.title.bold())
        VStack(spacing: 8) {
            if let progress = library.importProgress, progress.total > 0 {
                ProgressView(value: Double(progress.completed), total: Double(progress.total))
            } else {
                ProgressView().controlSize(.small)
            }
            Text(ImportText.progress(library.importProgress))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Button("Stop") { library.cancelImport() }
        }
        .frame(width: 260)
    }
}
