import Foundation
import SyncKit

/// What the app says about errors and warnings from SyncKit.
enum SyncMessage {
    static func text(for error: any Error) -> String {
        switch error {
        case let error as SyncError: text(for: error)
        // `SyncPlaceStore` says it in words for the person.
        case ObjectStoreError.unavailable(let reason): reason
        case is CloudDataCleared: "LocalMusic's data was deleted from your iCloud. Settings › Sync asks whether to go on."
        case is CloudAccountChanged: "Another Apple Account is signed in to iCloud. Settings › Sync asks whether to use it."
        case is ObjectStoreError: "Another device changed something at the same moment. Try again."
        default: error.localizedDescription
        }
    }

    private static func text(for error: SyncError) -> String {
        switch error {
        case .alreadySetUp: "One of your devices already syncs a library here. Add this device to it instead."
        case .notSetUp: "This device isn't set up for sync."
        case .notReady: "This device is still catching up. Try again after the next sync."
        case .thisDevice: "A device can't remove itself. Remove it on another device."
        case .removed: "This device was removed on another one."
        case .wrongCode: "That recovery code doesn't open this library. It may have been changed on another device."
        case .codeExpired: "The code has expired or was already used. Start again with a new one."
        case .incomplete: "Some of what your devices wrote hasn't arrived yet. Try again later."
        case .keyringIncomplete: "Part of the list of devices is missing. Sync one of your other devices, then try again."
        case .notOnEverySide: "One of those devices can't be kept. Leave it out, and add it again afterwards."
        case .needsNewerApp: "Your library was changed by a newer version of LocalMusic. Update the app on this device."
        case .keyringStalemate: "Your devices removed each other. Enter your recovery code to say which ones you still have."
        case .deleted: "This was deleted on another device."
        case .tooLarge: "This playlist has become too big to sync. Make a new one."
        case .unsound: "This change can't be saved."
        case .inUse: "The library is already open."
        case .unreadableCopy: "This device's copy of the library can't be read, because its key is missing. That happens when the app moves to another device."
        case .contentLost: "A song's file on this device is damaged. Import it again."
        case .notUploadedYet: "The device that added this song hasn't finished uploading it."
        case .notDownloaded: "This song isn't on this device yet."
        case .damaged, .untrusted, .unknownKeyring, .replaced: "Something that syncs is damaged or hasn't arrived yet. Try again later."
        }
    }

    static let noCloud = "This library syncs through iCloud, but this copy of LocalMusic wasn't built to use it."

    /// - Parameter device: the name of the device that the warning is about.
    static func text(for warning: SyncWarning, device: String) -> String {
        switch warning {
        case .cloudCleared:
            "LocalMusic's data was deleted from your iCloud. Your library is still on this device, but nothing syncs. Do you want to put it back in iCloud?"
        case .cloudAccountChanged:
            "Another Apple Account is signed in to iCloud on this device, so nothing syncs. Sign in with the one from before, or sync with this one from now on."
        case .needsNewerApp:
            "Another device has a newer version of LocalMusic. Update the app on this one to get its changes."
        case .tooLarge(let count):
            count == 1 ? "A playlist has become too big to sync. Make smaller ones from it, then delete it on each device."
                : "\(count) playlists have become too big to sync. Make smaller ones from them, then delete them on each device."
        case .returned(let ids, let names, _):
            if ids.count > 1 {
                "“\(names[0])” and \(ids.count - 1) more songs were deleted, but “\(device)” added them again."
            } else if ids.first?.kind == Playlist.kind {
                "The playlist “\(names[0])” was deleted, but it's back, because “\(device)” changed it before it knew."
            } else {
                "The song “\(names[0])” was deleted, but “\(device)” added it again."
            }
        case .recoveryCodeChanged:
            "Another device changed the recovery code. The one you saved before no longer works."
        case .disputed:
            "Your devices removed each other, or the recovery code was changed on two of them at once. Until that's settled, deleted songs still take up space where you sync."
        case .held:
            "“\(device)” was removed, but the device that removed it was removed too. Do you still have it? This device sends no changes until you decide."
        case .leftOut:
            "This device isn't on the list of devices any more, because another change to the list came first. Add it again from another device if this doesn't go away."
        case .otherVault(let wins):
            wins ? "Another device turned on sync at the same time. If it's yours, add this device to that library."
                : "Another device turned on sync at the same time. If it's yours, add it to this library."
        case .quiet:
            "“\(device)” hasn't synced for more than two weeks. If you no longer have it, remove it."
        case .damaged(let count):
            count == 1 ? "A synced file is damaged. Some changes may not arrive."
                : "\(count) synced files are damaged. Some changes may not arrive."
        case .behind:
            "Changes from “\(device)” don't arrive completely. Open LocalMusic on that device."
        }
    }
}
