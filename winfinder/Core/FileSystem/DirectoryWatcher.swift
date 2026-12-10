import CoreServices
import Foundation

/// Event-driven notification of changes inside one directory (FSEvents).
/// Events are delivered on the main queue; the stream stops when the watcher is released.
nonisolated final class DirectoryWatcher {
    private final class Target: Sendable {
        let onChange: @MainActor () -> Void
        init(onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    }

    private let stream: FSEventStreamRef

    init?(path: String, onChange: @escaping @MainActor () -> Void) {
        // The stream retains the target, so a late callback can never touch freed memory.
        let target = Unmanaged.passRetained(Target(onChange: onChange))
        var context = FSEventStreamContext(
            version: 0,
            info: target.toOpaque(),
            retain: nil,
            release: { info in
                guard let info else { return }
                Unmanaged<Target>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let target = Unmanaged<Target>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { target.onChange() }
        }
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, [path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes)
        ) else {
            target.release()
            return nil
        }
        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return nil
        }
        self.stream = stream
    }

    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
