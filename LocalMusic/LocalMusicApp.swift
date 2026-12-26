import SwiftUI
import SyncKit
import SyncKitUI

@main
struct LocalMusicApp: App {
    @State private var stores: AppStores
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    /// For the window, the menus and the settings. On an iPad, each window has
    /// one of its own.
    @State private var app: AppModel
    #else
    @Environment(\.scenePhase) private var scenePhase
    #endif

    init() {
        Log.ui.info("App launched")
        CrashDiagnosticsService.shared.setEnabled(UserDefaults.standard.bool(forKey: "crashReportingEnabled"))
        let stores = AppStores()
        _stores = State(initialValue: stores)
        #if os(macOS)
        _app = State(initialValue: AppModel(
            player: stores.player, library: stores.library, sync: stores.sync, purchases: stores.purchases
        ))
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        Window("LocalMusic", id: "main") {
            window(app)
                .frame(minWidth: 380, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
                // The folder's disk may be back, or the library complete.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    stores.purchases.look()
                }
                .onChange(of: stores.sync.isGettingLibrary) { stores.purchases.look() }
        }
        .defaultSize(width: 1100, height: 720)
        .commands { AppCommands(app: app) }

        Settings {
            SettingsView()
                .stores(of: app)
        }
        #else
        WindowGroup {
            window(AppModel(player: stores.player, library: stores.library, sync: stores.sync))
                .onChange(of: scenePhase, initial: true) { _, phase in
                    Log.ui.debug("Scene phase: \(String(describing: phase))")
                    stores.setActive(phase == .active)
                }
        }
        #endif
    }

    private func window(_ app: AppModel) -> some View {
        AppWindow(app: app) { await stores.open(startingOver: $0) }
            .environment(stores.library)
            .environment(stores.player)
            .environment(stores.sync)
            .onChange(of: stores.library.tracks) { _, _ in
                stores.player.refreshTrackMetadata { stores.library.track($0) }
            }
            .task { await stores.open() }
    }
}

/// What all windows of the app share, and how the library opens.
@MainActor
final class AppStores {
    let player = AudioPlayerManager()
    let library = LibraryStore()
    let sync = SyncStore()

    #if os(macOS)
    let purchases = PurchaseStore()

    /// A Mac app syncs in the background too, because it keeps running there.
    private var isActive = true
    #else
    /// As a value, because `open` needs the current one after it has waited.
    private var isActive = false
    #endif

    /// Unit tests run inside the app, and must not open the real library.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func setActive(_ isActive: Bool) {
        self.isActive = isActive
        if isActive, !library.status.isReady {
            // The Keychain may have been locked before.
            Task { await open() }
        } else {
            sync.setActive(isActive)
        }
    }

    /// - Parameter startingOver: delete this device's copy of the library
    ///   first. The person confirmed it.
    func open(startingOver: Bool = false) async {
        guard library.vault == nil, !Self.isTesting else { return }
        #if os(macOS)
        SpaceBar.control(player)
        SharedSong.removeAll()
        if startingOver { purchases.forgetCopied() }
        #else
        LibraryFolder.removeOldFiles()
        #endif
        #if DEBUG
        let startingOver = startingOver || UITest.startsOver
        if UITest.startsOver { UserDefaults.standard.removeObject(forKey: "hasBegun") }
        #endif
        LibraryFolder.removeOldSettings()
        let places = sync.places, name = Device.name, kind = SyncText.deviceKind
        let isOpen = await library.open {
            let folder = try LibraryFolder.url()
            if startingOver { try LibraryFolder.remove() }
            return MusicVault(engine: try SyncEngine(
                app: MusicVault.app, folder: folder, store: places,
                secrets: KeychainSecretStore.localMusic, deviceName: name, deviceKind: kind
            ))
        }
        guard isOpen, let engine = library.vault?.engine else { return }
        player.use(engine, artwork: library.artwork)
        await sync.start(library)
        sync.setActive(isActive)
        #if os(macOS)
        purchases.start(library, sync: sync)
        #endif
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Music goes on playing when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
#endif

#if DEBUG
/// What LocalMusicUITests asks for in the environment. UI tests can't use the
/// system's folder picker, or iCloud.
enum UITest {
    /// Whether to delete what earlier tests left on the simulator.
    static let startsOver = ProcessInfo.processInfo.environment["UITEST_STARTS_OVER"] != nil
    /// What Import picks.
    static let musicFolder = folder("UITEST_MUSIC_FOLDER")
    /// Where the library syncs in place of iCloud.
    static let syncFolder = folder("UITEST_SYNC_FOLDER")

    private static func folder(_ name: String) -> URL? {
        ProcessInfo.processInfo.environment[name].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
#endif
