import Foundation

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
