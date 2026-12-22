import AppKit
import SwiftUI
import SyncKit

@main
struct LocalMusicMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app = AppModel()

    var body: some Scene {
        Window("LocalMusic", id: "main") {
            MainWindow()
                .frame(minWidth: 760, minHeight: 480)
                .environment(app)
                .environment(app.library)
                .environment(app.player)
                .environment(app.sync)
                .task { await app.open() }
        }
        .defaultSize(width: 1100, height: 720)
        .commands { AppCommands(app: app) }

        Settings {
            SettingsWindow()
                .environment(app)
                .environment(app.library)
                .environment(app.sync)
        }

        Window("Logs", id: "logs") {
            LogsWindow()
        }
        .defaultSize(width: 760, height: 480)
        .defaultLaunchBehavior(.suppressed)
        .commandsRemoved()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Music goes on playing when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
