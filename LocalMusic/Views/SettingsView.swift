import SwiftUI

struct SettingsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(SyncStore.self) private var sync

    private static let githubURL = URL(string: "https://github.com/j23n/localmusic")!

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var showFolderPicker = false
    @AppStorage("crashReportingEnabled") private var crashReportingEnabled = false
    private let crashService = CrashDiagnosticsService.shared

    var body: some View {
        NavigationStack {
            List {
                syncSection
                importSection

                Section("Stats") {
                    LabeledContent("Total Songs", value: "\(library.tracks.count)")
                    LabeledContent("Total Playlists", value: "\(library.playlists.count)")
                }

                Section {
                    Toggle("Crash Reporting", isOn: $crashReportingEnabled)
                } header: {
                    Text("Crash Reporting")
                } footer: {
                    Text("When on, LocalMusic captures crash details and recent log entries on this device. Nothing is sent automatically — if a crash is captured, a banner appears here in Settings and you can choose to share the report with the developer. Logs include file names and folder paths from your library. Off by default. App Store crash analytics (system-level) are unaffected by this setting.")
                }

                if crashReportingEnabled, crashService.hasPendingCrash {
                    crashSection
                }

                Section("Diagnostics") {
                    NavigationLink {
                        LogsView()
                    } label: {
                        Label("Logs", systemImage: "doc.text.magnifyingglass")
                    }
                    LabeledContent("Version", value: appVersion)
                }

                Section("About") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("LocalMusic plays your own audio files and keeps them in step on your devices, end-to-end encrypted — no streaming, no accounts.")
                            .font(.callout)

                        Text("Found a bug or have feedback? Open an issue or get in touch:")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    Button {
                        openURL(Self.githubURL)
                    } label: {
                        LabeledContent {
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } label: {
                            Label("GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                    .tint(.primary)

                    NavigationLink {
                        AcknowledgmentsView()
                    } label: {
                        Label("Acknowledgments", systemImage: "heart.text.square")
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showFolderPicker) {
                DocumentPicker { library.importSongs(from: $0) }
            }
            .onChange(of: crashReportingEnabled) { _, newValue in
                crashService.setEnabled(newValue)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { crashService.refreshPendingCrash() }
            }
        }
    }

    private var syncSection: some View {
        Section {
            NavigationLink {
                SyncView()
            } label: {
                LabeledContent {
                    Text(syncStatus)
                } label: {
                    Label("Sync", systemImage: sync.warnings.isEmpty ? "arrow.triangle.2.circlepath" : "exclamationmark.triangle")
                }
            }
            .accessibilityIdentifier("sync")
        } header: {
            Text("Sync")
        } footer: {
            if sync.phase == .off {
                Text("Your library is only on this device and isn't in its backups. Turn on sync, or keep the files you imported.")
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

    private var importSection: some View {
        Section("Import") {
            Button {
                showFolderPicker = true
            } label: {
                Label("Import from Folder", systemImage: "folder")
            }
            .tint(.primary)
            .disabled(library.isImporting || library.status != .ready)

            if let folder = library.musicFolder {
                Button {
                    Task { await library.importAgain() }
                } label: {
                    Label("Import New Songs from “\(folder.lastPathComponent)”", systemImage: "arrow.clockwise")
                }
                .disabled(library.isImporting || library.status != .ready)
            }

            if library.isImporting {
                VStack(alignment: .leading, spacing: 4) {
                    if let progress = library.importProgress, progress.total > 0 {
                        ProgressView(value: Double(progress.completed), total: Double(progress.total))
                    }
                    Text(ImportText.progress(library.importProgress))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Button("Stop Importing", role: .destructive) { library.cancelImport() }
            } else if let summary = library.importSummary {
                Text(ImportText.summary(summary))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var crashSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("LocalMusic crashed last session", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Text("A crash report was captured. You can share it with the developer to help diagnose the issue, or dismiss it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)

            Button {
                shareCrashReport()
            } label: {
                Label("Share Crash Report", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                crashService.clearPendingCrash()
            } label: {
                Label("Dismiss", systemImage: "xmark.circle")
            }
        }
    }

    private func shareCrashReport() {
        let stamp = Date().formatted(.iso8601.year().month().day())
        var items: [Any] = []

        if let data = crashService.pendingCrashReport() {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("localmusic-crash-\(stamp).json")
            if (try? data.write(to: url, options: .atomic)) != nil {
                items.append(url)
            }
        }

        if let data = crashService.recentLogTail() {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("localmusic-logs-\(stamp).txt")
            if (try? data.write(to: url, options: .atomic)) != nil {
                items.append(url)
            }
        }

        guard !items.isEmpty else { return }
        ShareSheet.present(items: items)
    }
}
