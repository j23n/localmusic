import Foundation
import SyncKit

/// What the app says about errors and warnings from SyncKit.
enum SyncMessage {
    static func text(for error: any Error) -> String {
        switch error {
        case let error as SyncError: text(for: error)
        case ObjectStoreError.unavailable: "The sync folder can't be reached. Check your connection, then try again."
        case is ObjectStoreError: "The sync folder changed at the same moment. Try again."
        default: error.localizedDescription
        }
    }

    private static func text(for error: SyncError) -> String {
        switch error {
        case .alreadySetUp: "The sync folder already has a library. Add this device to it instead."
        case .notSetUp: "This device isn't set up for sync."
        case .notReady: "This device is still catching up. Try again after the next sync."
        case .thisDevice: "A device can't remove itself. Remove it on another device."
        case .removed: "This device was removed on another one."
        case .wrongCode: "That recovery code doesn't open this library. It may have been changed on another device."
        case .codeExpired: "The code has expired or was already used. Start again with a new one."
        case .incomplete: "The sync folder doesn't show everything your devices wrote. It may still be syncing."
        case .keyringIncomplete: "Part of the list of devices is missing from the sync folder. Sync one of your other devices, then try again."
        case .notOnEverySide: "One of those devices can't be kept. Leave it out, and add it again afterwards."
        case .needsNewerApp: "Your library was changed by a newer version of LocalMusic. Update the app on this device."
        case .keyringStalemate: "Your devices removed each other. Enter your recovery code to say which ones you still have."
        case .deleted: "This was deleted on another device."
        case .tooLarge: "This playlist has become too big to sync. Make a new one."
        case .inUse: "The library is already open."
        case .unreadableCopy: "This device's copy of the library can't be read, because its key is missing. That happens when the app moves to another device."
        case .contentLost: "A song's file on this device is damaged. Import it again."
        case .notUploadedYet: "The device that added this song hasn't finished uploading it."
        case .notDownloaded: "This song isn't on this device yet."
        case .damaged, .untrusted, .unknownKeyring, .replaced: "Something in the sync folder is damaged or hasn't arrived yet. Try again later."
        }
    }

    /// - Parameter device: the name of the device that the warning is about.
    static func text(for warning: SyncWarning, device: String) -> String {
        switch warning {
        case .recoveryCodeChanged:
            "Another device changed the recovery code. The one you saved before no longer works."
        case .disputed:
            "Your devices removed each other, or the recovery code was changed on two of them at once. Until that's settled, nothing is deleted from the sync folder."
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
            count == 1 ? "A file in the sync folder is damaged. Some changes may not arrive."
                : "\(count) files in the sync folder are damaged. Some changes may not arrive."
        case .behind:
            "Changes from “\(device)” don't arrive completely. Open LocalMusic on that device."
        }
    }
}
