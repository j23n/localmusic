import CoreTransferable
import SwiftUI

/// The settings: a window with tabs on a Mac, and a sheet elsewhere.
struct SettingsView: View {
    /// What the sheet shows. A Mac's window has all parts in its tabs.
    var part = AppModel.SettingsPart.all
    @Environment(AppModel.self) private var app
    @Environment(SyncStore.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        content
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { CrashDiagnosticsService.shared.refreshPendingCrash() }
            }
    }

    #if os(macOS)
    private var content: some View {
        @Bindable var app = app
        return TabView(selection: $app.settingsTab) {
            Tab("Sync", systemImage: "icloud", value: AppModel.SettingsPart.sync) { SyncView() }
            Tab("Library", systemImage: "music.note.list", value: AppModel.SettingsPart.library) {
                Form { LibrarySettings() }
            }
            Tab("About", systemImage: "info.circle", value: AppModel.SettingsPart.about) {
                Form { AboutSettings() }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .frame(width: 560, height: height)
    }

    /// What the tab usually needs. Its form scrolls when it needs more.
    private var height: CGFloat {
        switch app.settingsTab {
        case .sync: sync.phase == .off || sync.phase == .removed ? 330 : 480
        case .about: 410
        case .library, .all: 370
        }
    }
    #else
    private var content: some View {
        NavigationStack {
            Group {
                if part == .sync {
                    SyncView()
                } else {
                    Form {
                        Section {
                            NavigationLink {
                                SyncView()
                            } label: {
                                LabeledContent {
                                    Text(syncStatus)
                                } label: {
                                    Label("Sync", systemImage: sync.warnings.isEmpty ? "icloud" : "exclamationmark.icloud")
                                }
                            }
                            .accessibilityIdentifier("sync")
                        } footer: {
                            if sync.phase == .off {
                                Text("Your library is only on \(Device.this) and isn't in its backups. Turn on sync, or keep the files you imported.")
                            }
                        }
                        LibrarySettings()
                        AboutSettings()
                    }
                    .navigationTitle("Settings")
                    .inlineTitle()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var syncStatus: String {
        switch sync.phase {
        case .off: "Off"
        case .catchingUp: "Catching up"
        case .on: sync.problem == nil ? "On" : "Not syncing"
        case .removed: "Removed"
        }
    }
    #endif
}

/// Opens the settings.
struct SettingsOpener<Label: View>: View {
    let part: AppModel.SettingsPart
    @ViewBuilder let label: Label
    @Environment(AppModel.self) private var app
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    var body: some View {
        Button {
            #if os(macOS)
            if part != .all { app.settingsTab = part }
            openSettings()
            #else
            app.settingsSheet = part
            #endif
        } label: {
            label
        }
    }
}

/// Opens the settings. A dot says that something there needs attention.
struct SettingsButton: View {
    @Environment(SyncStore.self) private var sync
    @AppStorage("crashReportingEnabled") private var isCrashReportingOn = false
    private let crashes = CrashDiagnosticsService.shared

    var body: some View {
        SettingsOpener(part: .all) {
            Image(systemName: "gear")
                .overlay(alignment: .topTrailing) {
                    if !sync.warnings.isEmpty || isCrashReportingOn && crashes.hasPendingCrash {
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

// MARK: - Library

/// The sections about the songs, importing and exporting.
private struct LibrarySettings: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync
    @State private var isPickingImport = false
    @State private var export: AppModel.Export?
    @State private var isRemovingDownloads = false

    var body: some View {
        songs.disabled(library.status != .ready)
        transfers.disabled(library.status != .ready)
    }

    private var songs: some View {
        @Bindable var sync = sync
        let here = library.tracks.count { library.isOnDevice($0) }
        return Section("Songs") {
            LabeledContent {} label: {
                Text(WindowText.count(library.tracks.count, "song") + ", " + WindowText.count(library.playlists.count, "playlist"))
                Text(here == library.tracks.count ? "All of them are on \(Device.this)" : WindowText.count(here, "song") + " on \(Device.this)")
            }
            Toggle(isOn: $sync.keepsAllSongs) {
                Text("Keep every song on \(Device.this)")
                Text("When off, songs from other devices download when you play them.")
            }
            if !sync.keepsAllSongs, sync.phase == .on {
                ActionRow("Downloaded songs", "Songs that aren't safe in the sync folder yet stay on \(Device.this).", button: "Remove Downloads") {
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

    private var transfers: some View {
        Section {
            Group {
                ActionRow("Import a folder", "Copies its songs and .m3u, .m3u8, and .pls playlists.", button: "Import a Folder", asksMore: true) {
                    isPickingImport = true
                }
                .importPicker(isPresented: $isPickingImport)
                if let folder = library.musicFolder {
                    ActionRow("Import again", "Adds what's new in “\(folder.lastPathComponent)”.", button: "Import New Songs") {
                        Task { await library.importAgain() }
                    }
                }
                ActionRow("Export the library", "Writes ordinary audio files and .m3u8 playlists to a folder.", button: "Export Library", asksMore: true) {
                    export = AppModel.Export(tracks: library.tracks, playlists: library.playlists)
                }
                .disabled(library.tracks.isEmpty || app.exportProgress != nil)
                .exportPicker($export)
            }
            .disabled(library.isImporting)
            if library.isImporting {
                ImportProgressView()
                Button("Stop Importing", role: .destructive) { library.cancelImport() }
            }
            if let progress = app.exportProgress {
                ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1))) {
                    Text("Exporting \(progress.completed) of \(progress.total)…").monospacedDigit()
                }
                Button("Stop Exporting", role: .destructive) { app.cancelExport() }
            }
        } header: {
            Text("Import and Export")
        } footer: {
            if let summary = library.importSummary {
                Text(ImportText.summary(summary))
            } else {
                Text("Imported songs take up space twice, once in the original folder and once in LocalMusic.")
            }
        }
    }
}

// MARK: - About

/// The sections about crash reports, logs and the app itself.
struct AboutSettings: View {
    static let gitHub = URL(string: "https://github.com/j23n/localmusic")

    @AppStorage("crashReportingEnabled") private var isCrashReportingOn = false
    @State private var crashes = CrashDiagnosticsService.shared

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "1.0.0") (\(info?["CFBundleVersion"] as? String ?? "1"))"
    }

    var body: some View {
        Section {
            Toggle("Crash reporting", isOn: $isCrashReportingOn)
                .onChange(of: isCrashReportingOn) { _, isOn in crashes.setEnabled(isOn) }
            if isCrashReportingOn, crashes.hasPendingCrash {
                LabeledContent {} label: {
                    Text("LocalMusic crashed")
                    Text("You can send the report to the developer.")
                }
                ShareLink("Share Crash Report…", item: CrashReport(), preview: SharePreview("LocalMusic crash report"))
                Button("Dismiss Crash Report") { crashes.clearPendingCrash() }
            }
            PageLink("Logs") { LogsView() }
        } header: {
            Text("Diagnostics")
        } footer: {
            Text("When crash reporting is on, LocalMusic captures crash details and recent log entries on \(Device.this). Nothing is sent automatically. Logs can include file names from your library.")
        }

        Section("About") {
            Text("LocalMusic keeps your own music on your own devices, end-to-end encrypted. No streaming, no accounts.")
            LabeledContent("Version", value: version)
            PageLink("Acknowledgments") { AcknowledgmentsView() }
            if let url = Self.gitHub { Link("LocalMusic on GitHub", destination: url) }
        }
    }
}

/// The last crash and what the app logged before it, as a file that's written
/// when the person shares it.
private struct CrashReport: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { _ in
            let report = await MainActor.run {
                let crashes = CrashDiagnosticsService.shared
                var report = crashes.pendingCrashReport() ?? Data()
                report.append(Data("\n\nLog\n\n".utf8))
                report.append(crashes.recentLogTail() ?? Data())
                return report
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("localmusic-crash.txt")
            try report.write(to: file, options: .atomic)
            return SentTransferredFile(file)
        }
    }
}
