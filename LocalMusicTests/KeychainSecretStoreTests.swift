import Foundation
import Testing
@testable import LocalMusic

struct KeychainSecretStoreTests {
    @Test func keepsChangesAndRemovesASecret() throws {
        let store = KeychainSecretStore(service: "com.j23n.localmusic.tests.\(UUID().uuidString)")
        defer { try? store.remove("key") }
        #expect(try store.read("key") == nil)

        try store.write("key", Data("first".utf8))
        #expect(try store.read("key") == Data("first".utf8))
        #expect(try store.read("other") == nil)

        try store.write("key", Data("second".utf8))
        #expect(try store.read("key") == Data("second".utf8))

        try store.remove("key")
        #expect(try store.read("key") == nil)
        try store.remove("key")
    }
}
