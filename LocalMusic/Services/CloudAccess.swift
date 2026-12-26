import Foundation
import SyncKit
#if os(macOS)
import Security
#endif

/// The app's iCloud container.
enum CloudAccess {
    static let container = "iCloud.com.j23n.localmusic.app"

    /// The store in iCloud, or `nil` in a build that wasn't signed for it.
    /// CloudKit stops an app that uses it without the entitlements.
    static func store() -> CloudKitObjectStore? {
        guard isAllowed(by: Entitlements.ofThisApp()), let folder = try? LibraryFolder.url() else { return nil }
        return CloudKitObjectStore(container: container, folder: folder, secrets: KeychainSecretStore.localMusic)
    }

    static func isAllowed(by entitlements: [String: Any]) -> Bool {
        let services = entitlements[Entitlements.services] as? [String] ?? []
        let containers = entitlements[Entitlements.containers] as? [String] ?? []
        return services.contains("CloudKit") && containers.contains(container)
    }
}

extension KeychainSecretStore {
    /// The keys of the library. A Mac build that isn't signed with a profile
    /// has to work too, such as CI's, and every build must say so.
    static var localMusic: KeychainSecretStore { KeychainSecretStore(service: "com.j23n.localmusic.synckit", fallsBackToLoginKeychain: true) }
}

/// What the app may do, as it was signed.
enum Entitlements {
    static let services = "com.apple.developer.icloud-services"
    static let containers = "com.apple.developer.icloud-container-identifiers"

    static func ofThisApp() -> [String: Any] {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return [:] }
        return SecTaskCopyValuesForEntitlements(task, [services, containers] as CFArray, nil) as? [String: Any] ?? [:]
        #else
        // Only a Mac can ask the system.
        guard let url = Bundle.main.executableURL, let file = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [:] }
        return read(from: file)
        #endif
    }

    /// Reads them from the signature of a program for one kind of processor,
    /// as a device's are. Returns nothing when there are none.
    static func read(from program: Data) -> [String: Any] {
        guard let signature = signature(of: program), signature.bigEndian(at: 0) == 0xfade_0cc0, let count = signature.bigEndian(at: 8) else { return [:] }
        // An index of the signature's parts: the kind of each, and where it is.
        for entry in 0..<min(count, 64) {
            guard let kind = signature.bigEndian(at: 12 + entry * 8), let start = signature.bigEndian(at: 16 + entry * 8) else { return [:] }
            guard kind == 5, signature.bigEndian(at: start) == 0xfade_7171, let size = signature.bigEndian(at: start + 4), size > 8,
                  let list = signature.part(start + 8, size - 8) else { continue }
            return (try? PropertyListSerialization.propertyList(from: list, format: nil)) as? [String: Any] ?? [:]
        }
        return [:]
    }

    private static func signature(of program: Data) -> Data? {
        // A 64-bit Mach-O header, then its load commands.
        guard program.littleEndian(at: 0) == 0xfeed_facf, let count = program.littleEndian(at: 16) else { return nil }
        var place = 32
        for _ in 0..<min(count, 10_000) {
            guard let kind = program.littleEndian(at: place), let size = program.littleEndian(at: place + 4), size >= 8 else { return nil }
            // LC_CODE_SIGNATURE
            if kind == 0x1d {
                guard let start = program.littleEndian(at: place + 8), let length = program.littleEndian(at: place + 12) else { return nil }
                return program.part(start, length)
            }
            place += size
        }
        return nil
    }
}

private extension Data {
    func part(_ start: Int, _ count: Int) -> Data? {
        guard start >= 0, count >= 0, start <= self.count, count <= self.count - start else { return nil }
        return Data(self[startIndex + start ..< startIndex + start + count])
    }

    func bigEndian(at place: Int) -> Int? { part(place, 4)?.reduce(0) { $0 << 8 | Int($1) } }
    func littleEndian(at place: Int) -> Int? { part(place, 4)?.reversed().reduce(0) { $0 << 8 | Int($1) } }
}
