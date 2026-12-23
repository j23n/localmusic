import AppKit
import SwiftUI
import SyncKit

struct SettingsWindow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.settingsTab) {
            Tab("Sync", systemImage: "icloud", value: AppModel.SettingsTab.sync) { SyncSettings() }
            Tab("Library", systemImage: "music.note.list", value: AppModel.SettingsTab.library) { LibrarySettings() }
            Tab("About", systemImage: "info.circle", value: AppModel.SettingsTab.about) { AboutSettings() }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 580)
    }
}

/// A row with a name, a line that explains it, and a control.
struct SettingRow<Control: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let control: Control

    var body: some View {
        LabeledContent {
            control
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

struct LibrarySettings: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var isPickingFolder = false
    @State private var isRemovingDownloads = false

    var body: some View {
        @Bindable var sync = sync
        let here = library.tracks.count { library.isOnDevice($0) }
        Form {
            Section("Songs") {
                SettingRow(
                    title: WindowText.count(library.tracks.count, "song") + ", " + WindowText.count(library.playlists.count, "playlist"),
                    detail: here == library.tracks.count ? "All of them are on this Mac" : WindowText.count(here, "song") + " on this Mac"
                ) { EmptyView() }
                Toggle(isOn: $sync.keepsAllSongs) {
                    Text("Keep every song on this Mac")
                    Text("When off, songs from other devices download when you play them.")
                }
                .toggleStyle(.switch)
                if !sync.keepsAllSongs, sync.phase == .on {
                    SettingRow(title: "Downloaded songs", detail: "Songs that aren't safe in the sync folder yet stay on this Mac.") {
                        Button("Remove Downloads") {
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

            Section {
                SettingRow(title: "Import a folder", detail: "Copies its songs and .m3u, .m3u8, and .pls playlists.") {
                    Button("Import…") { isPickingFolder = true }
                }
                if let folder = library.musicFolder {
                    SettingRow(title: "Import again", detail: "Adds what's new in “\(folder.lastPathComponent)”.") {
                        Button("Import New Songs") { Task { await library.importAgain() } }
                    }
                }
                SettingRow(title: "Export the library", detail: "Writes ordinary audio files and .m3u8 playlists to a folder.") {
                    Button("Export…") { app.exportLibrary() }
                        .disabled(library.tracks.isEmpty || app.exportProgress != nil)
                }
            } header: {
                Text("Import and Export")
            } footer: {
                if library.isImporting {
                    Text(ImportText.progress(library.importProgress)).monospacedDigit()
                } else {
                    Text("Imported songs take up space twice, once in the original folder and once in LocalMusic.")
                }
            }
            .disabled(library.isImporting)
        }
        .disabled(library.status != .ready)
        .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { library.importSongs(from: folder) }
        }
        .fileDialogConfirmationLabel("Import")
    }
}

struct AboutSettings: View {
    static let gitHub = URL(string: "https://github.com/j23n/localmusic")

    @AppStorage("crashReportingEnabled") private var isCrashReportingOn = false
    @Environment(\.openWindow) private var openWindow
    @State private var crashes = CrashDiagnosticsService.shared
    @State private var showsAcknowledgments = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Crash reporting", isOn: $isCrashReportingOn)
                    .toggleStyle(.switch)
                if isCrashReportingOn, crashes.hasPendingCrash {
                    SettingRow(title: "LocalMusic crashed", detail: "You can send the report to the developer.") {
                        Button("Save Report…", action: saveCrashReport)
                        Button("Dismiss") { crashes.clearPendingCrash() }
                    }
                }
                LabeledContent("Logs") { Button("Open Logs") { openWindow(id: "logs") } }
            } header: {
                Text("Diagnostics")
            } footer: {
                Text("When crash reporting is on, LocalMusic captures crash details and recent log entries on this Mac. Nothing is sent automatically. Logs can include file names from your library.")
            }

            Section("About") {
                Text("LocalMusic keeps your own music on your own devices, end-to-end encrypted. No streaming, no accounts.")
                LabeledContent("Version", value: version)
                LabeledContent("Acknowledgments") { Button("Show") { showsAcknowledgments = true } }
                if let url = Self.gitHub { Link("LocalMusic on GitHub", destination: url) }
            }
        }
        .onChange(of: isCrashReportingOn) { _, isOn in crashes.setEnabled(isOn) }
        .sheet(isPresented: $showsAcknowledgments) {
            AcknowledgmentsView()
                .frame(width: 560, height: 480)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { showsAcknowledgments = false } }
                }
        }
    }

    private func saveCrashReport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "localmusic-crash-\(Date().formatted(.iso8601.year().month().day())).txt"
        guard panel.runModal() == .OK, let file = panel.url else { return }
        var report = crashes.pendingCrashReport() ?? Data()
        report += Data("\n\nLog\n\n".utf8) + (crashes.recentLogTail() ?? Data())
        do { try report.write(to: file) } catch { Log.ui.error("Couldn't save the crash report: \(error.localizedDescription)") }
    }
}
