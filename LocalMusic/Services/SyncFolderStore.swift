import Foundation
import SyncKit

/// Where SyncKit's sealed objects go: a folder the person picks, such as one
/// in iCloud Drive or one that Syncthing keeps in step. Before they pick one,
/// everything fails as if there were no connection.
final class SyncFolderStore: ObjectStore {
    /// The objects get a folder of their own inside the picked one.
    static let subfolder = "LocalMusic Sync"

    private let state = Protected<FolderObjectStore?>(nil)

    /// - Parameter folder: the folder the person picked, or `nil` for none.
    ///   Picking the folder with the objects itself works, too.
    func use(_ folder: URL?, access: any FolderAccess) {
        let store = folder.map { folder in
            let objects = folder.lastPathComponent == Self.subfolder
                ? folder : folder.appendingPathComponent(Self.subfolder, isDirectory: true)
            return FolderObjectStore(folder: objects, files: access)
        }
        state.withLock { $0 = store }
    }

    private func store() throws -> FolderObjectStore {
        guard let store = state.withLock({ $0 }) else { throw ObjectStoreError.unavailable("no sync folder") }
        return store
    }

    func list(_ prefix: String) async throws -> [String] { try await store().list(prefix) }
    func get(_ name: String) async throws -> Data { try await store().get(name) }
    func create(_ name: String, _ data: Data) async throws { try await store().create(name, data) }
    func delete(_ name: String) async throws { try await store().delete(name) }
    func isStored(_ name: String) async throws -> Bool { try await store().isStored(name) }
}

/// A value behind a lock, for types that aren't actors.
///
/// `@unchecked Sendable` because `value` is only reached with the lock held.
final class Protected<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func withLock<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        try lock.withLock { try body(&value) }
    }
}
