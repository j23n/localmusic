import Foundation
import Testing
@testable import LocalMusic

/// Whether a build may use iCloud, from its signature.
struct CloudAccessTests {
    private let allowed: [String: Any] = [Entitlements.services: ["CloudKit"], Entitlements.containers: [CloudAccess.container]]

    @Test func iCloud_needsTheServiceAndTheContainer() {
        #expect(CloudAccess.isAllowed(by: allowed))
        #expect(!CloudAccess.isAllowed(by: [:]))
        #expect(!CloudAccess.isAllowed(by: [Entitlements.services: ["CloudKit"], Entitlements.containers: ["iCloud.com.example"]]))
        #expect(!CloudAccess.isAllowed(by: [Entitlements.containers: [CloudAccess.container]]))
    }

    /// Tests aren't signed for iCloud, and using it would stop them.
    @Test func thisBuild_hasNoStore() {
        #expect(CloudAccess.store() == nil)
    }

    @Test func entitlements_areReadFromAProgram() throws {
        #expect(CloudAccess.isAllowed(by: Entitlements.read(from: try program(allowed))))
    }

    /// Any damaged or unsigned program has none, and doesn't stop the app.
    @Test func entitlements_ofADamagedProgramAreEmpty() throws {
        #expect(Entitlements.read(from: Data()).isEmpty)
        let program = try program(allowed)
        for length in stride(from: 0, to: program.count, by: 7) { #expect(Entitlements.read(from: program.prefix(length)).isEmpty) }
        for place in 0..<120 {
            var damaged = program
            damaged[place] ^= 0xff
            _ = Entitlements.read(from: damaged)
        }
    }

    #if os(macOS)
    /// What `codesign` writes, for each kind of processor on its own.
    @Test func entitlements_areReadFromASignedProgram() throws {
        let folder = try TestFolder(), copy = folder.url.appendingPathComponent("program")
        let list = try folder.file("list.plist", PropertyListSerialization.data(fromPropertyList: allowed, format: .xml, options: 0))
        try run("/usr/bin/lipo", ["/usr/bin/true", "-thin", "arm64e", "-output", copy.path])
        try run("/usr/bin/codesign", ["--force", "--sign", "-", "--entitlements", list.path, copy.path])
        #expect(CloudAccess.isAllowed(by: Entitlements.read(from: try Data(contentsOf: copy))))
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = try Process.run(URL(fileURLWithPath: tool), arguments: arguments)
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
    #endif

    /// The parts of a signed program that say what it may do.
    private func program(_ entitlements: [String: Any]) throws -> Data {
        func little(_ numbers: Int...) -> Data { numbers.reduce(into: Data()) { data, number in withUnsafeBytes(of: UInt32(number).littleEndian) { data.append(contentsOf: $0) } } }
        func big(_ numbers: Int...) -> Data { numbers.reduce(into: Data()) { data, number in withUnsafeBytes(of: UInt32(number).bigEndian) { data.append(contentsOf: $0) } } }
        let list = try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0)
        // Another part comes first, which holds nothing.
        let signature = big(0xfade_0cc0, 36 + list.count, 2, 0, 28, 5, 28) + big(0xfade_7171, 8 + list.count) + list
        // The header, a load command that doesn't matter, and the signature's.
        let start = 32 + 16 + 16
        return little(0xfeed_facf, 0, 0, 2, 2, 32, 0, 0) + little(0x1b, 16, 0, 0) + little(0x1d, 16, start, signature.count) + signature
    }
}
