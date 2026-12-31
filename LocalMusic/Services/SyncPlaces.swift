import Foundation
import SyncKit

extension SyncPlaceStore {
    /// The places that Slipcase can sync through: iCloud, a folder that the
    /// person picks, or their Nextcloud.
    ///
    /// - Parameters:
    ///   - cloud: iCloud, or what stands in for it in tests. `nil` in a build
    ///     that isn't signed for it.
    ///   - folder: keeps the list of an account's files. Not the engine's.
    static func localMusic(
        cloud: (any ObjectStore)?, reach: any FolderReach = PickedFolderReach(), folder: URL = LibraryFolder.services,
        secrets: any SecretStore = KeychainSecretStore.localMusic, deviceName: String, defaults: UserDefaults = .standard
    ) -> SyncPlaceStore {
        // Google Drive and OneDrive appear once their client IDs are here.
        let services = SyncServices(
            googleClientID: nil, microsoftClientID: nil, microsoftRedirect: nil,
            folder: folder, secrets: secrets, deviceName: "Slipcase (\(deviceName))"
        )
        // Every device looks for a folder with this name, so it never changes. It
        // has the app's old name.
        return SyncPlaceStore(cloud: cloud, folderName: "LocalMusic Sync", reach: reach, services: services, defaults: defaults)
    }
}
