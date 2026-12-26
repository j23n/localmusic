#if os(iOS)
import SwiftUI
import SyncKitUI

/// The system's share sheet for a file that has to be made first.
@MainActor
enum ShareSheet {
    static func present(items: [Any]) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // An iPad can show the app in more than one window.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
              let window = scene.keyWindow else { return }
        var top = window.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        sheet.popoverPresentationController?.sourceView = window
        sheet.popoverPresentationController?.sourceRect = CGRect(
            x: window.bounds.midX, y: window.safeAreaInsets.top, width: 0, height: 0
        )
        top?.present(sheet, animated: true)
    }
}

extension LibraryStore {
    /// Shares a readable copy of a song.
    func share(_ track: Track) async {
        guard let engine = vault?.engine else { return }
        do {
            ShareSheet.present(items: [try await SharedSong.export(track, from: engine)])
        } catch {
            errorMessage = SyncText.localMusic.text(for: error)
        }
    }
}
#endif
