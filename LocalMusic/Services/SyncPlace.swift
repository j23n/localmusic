import Foundation
import SyncKit

/// Where this build syncs the library.
enum SyncPlace: Sendable {
    /// The person's private iCloud database.
    case iCloud(CloudKitObjectStore)
    /// This build isn't signed for iCloud, so the library stays on this device.
    case nowhere
    /// Something in place of iCloud, for tests.
    case other(any ObjectStore)

    static func ofThisBuild() -> SyncPlace {
        #if DEBUG
        if let folder = UITest.syncFolder { return .other(FolderObjectStore(folder: folder)) }
        #endif
        return CloudAccess.store().map { .iCloud($0) } ?? .nowhere
    }

    /// What the engine gets.
    var store: any ObjectStore {
        switch self {
        case .iCloud(let store): store
        case .nowhere: NoStore()
        case .other(let store): store
        }
    }

    var cloud: CloudKitObjectStore? {
        if case .iCloud(let store) = self { store } else { nil }
    }

    var hasStore: Bool {
        if case .nowhere = self { false } else { true }
    }
}

/// Fails as if there were no connection.
private struct NoStore: ObjectStore {
    private let failure = ObjectStoreError.unavailable("This copy of LocalMusic can’t use iCloud.")

    func list(_ prefix: String) async throws -> [String] { throw failure }
    func get(_ name: String) async throws -> Data { throw failure }
    func create(_ name: String, _ data: Data) async throws { throw failure }
    func delete(_ name: String) async throws { throw failure }
}
