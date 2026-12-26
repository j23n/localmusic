#if os(macOS)
import CoreServices
import Foundation

/// Says when something changes in a folder or below it, until it's released.
/// Changes that come close together count as one.
final class FolderWatcher {
    private final class Callback: Sendable {
        let call: @Sendable () -> Void
        init(_ call: @escaping @Sendable () -> Void) { self.call = call }
    }

    private let stream: FSEventStreamRef

    /// Security-scoped access to `folder` must be active.
    init?(_ folder: URL, latency: TimeInterval = 2, onChange: @escaping @Sendable () -> Void) {
        let callback = Unmanaged.passRetained(Callback(onChange))
        var context = FSEventStreamContext(
            version: 0, info: callback.toOpaque(), retain: nil,
            release: { if let info = $0 { Unmanaged<Callback>.fromOpaque(info).release() } }, copyDescription: nil
        )
        guard let stream = FSEventStreamCreate(
            nil, { _, info, _, _, _, _ in if let info { Unmanaged<Callback>.fromOpaque(info).takeUnretainedValue().call() } },
            &context, [folder.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        ) else {
            callback.release()
            return nil
        }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, DispatchQueue(label: "FolderWatcher"))
        // Without events, the folder is still looked through now and then.
        if !FSEventStreamStart(stream) { Log.scan.warning("Couldn't watch a folder") }
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
#endif
