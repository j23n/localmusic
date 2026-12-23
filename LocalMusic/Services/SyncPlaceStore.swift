import Foundation
import SyncKit

/// Where the library syncs.
enum SyncPlace: String, CaseIterable, Sendable {
    /// The person's private iCloud database.
    case iCloud
    /// A folder the person picks, such as one that Syncthing keeps in step.
    case folder
}

/// A store in iCloud, as the app uses it. Tests have one of their own.
protocol CloudStore: ObjectStore {
    /// Goes on after the person deleted the app's data in iCloud's settings,
    /// or with another account.
    func startAgain() async throws
}

extension CloudKitObjectStore: CloudStore {}

/// Where SyncKit's sealed objects go: the person's iCloud, or a folder they
/// pick. The engine is made with it before that's known, and until then
/// everything fails as if there were no connection.
///
/// The reason in its errors is a sentence for the person.
final class SyncPlaceStore: ObjectStore {
    /// In a picked folder, the objects get a folder of their own.
    static let subfolder = "LocalMusic Sync"

    private struct Current {
        var store: any ObjectStore
        var place: SyncPlace
    }

    private let state = Protected<Current?>(nil)
    /// Called when iCloud's data or account isn't the one it was. Nothing
    /// syncs until the person has answered.
    private let onCloudChange = Protected<(@Sendable (SyncWarning) -> Void)?>(nil)

    /// - Parameter folder: the folder the person picked, or `nil` for none.
    ///   Picking the folder with the objects itself works, too.
    func use(_ folder: URL?, access: any FolderAccess) {
        let store = folder.map { folder in
            let objects = folder.lastPathComponent == Self.subfolder
                ? folder : folder.appendingPathComponent(Self.subfolder, isDirectory: true)
            return Current(store: FolderObjectStore(folder: objects, files: access), place: .folder)
        }
        state.withLock { $0 = store }
    }

    /// - Parameter cloud: `nil` when this build can't use iCloud.
    func use(_ cloud: (any CloudStore)?) {
        state.withLock { $0 = cloud.map { Current(store: $0, place: .iCloud) } }
    }

    func whenCloudChanges(_ action: @escaping @Sendable (SyncWarning) -> Void) {
        onCloudChange.withLock { $0 = action }
    }

    func list(_ prefix: String) async throws -> [String] { try await run { try await $0.list(prefix) } }
    func get(_ name: String) async throws -> Data { try await run { try await $0.get(name) } }
    func create(_ name: String, _ data: Data) async throws { try await run { try await $0.create(name, data) } }
    func delete(_ name: String) async throws { try await run { try await $0.delete(name) } }
    func isStored(_ name: String) async throws -> Bool { try await run { try await $0.isStored(name) } }

    private func run<T: Sendable>(_ body: (any ObjectStore) async throws -> T) async throws -> T {
        guard let current = state.withLock({ $0 }) else { throw ObjectStoreError.unavailable("There's no place to sync yet.") }
        do { return try await body(current.store) } catch ObjectStoreError.unavailable(let reason) {
            Log.sync.warning("The store in \(current.place.rawValue) is unavailable: \(reason)")
            throw ObjectStoreError.unavailable(Self.text(for: reason, in: current.place))
        } catch {
            if let warning = SyncWarning(cloudChange: error) { onCloudChange.withLock { $0 }?(warning) }
            throw error
        }
    }

    private static func text(for reason: String, in place: SyncPlace) -> String {
        switch place {
        case .folder: "The sync folder can't be reached. Check your connection, then try again."
        // SyncKit says what's wrong in words for the person.
        case .iCloud: "iCloud can't be used right now: \(reason)" + (reason.hasSuffix(".") ? "" : ".")
        }
    }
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
