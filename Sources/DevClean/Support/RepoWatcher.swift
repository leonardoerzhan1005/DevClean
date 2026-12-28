import Foundation

/// Watching the working copy through FSEvents.
///
/// The repository screen must stay true: a commit from the terminal,
/// a branch switch in the editor, a build that overwrote a file —
/// all of it has to show up on its own. Bursts are damped with a delay: one build
/// raises hundreds of events, and the status needs re-reading once.
final class RepoWatcher {

    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "devclean.repo.watch")
    private let box: CallbackBox

    init?(url: URL, debounce: TimeInterval = 0.4, onChange: @escaping () -> Void) {
        box = CallbackBox(debounce: debounce, action: onChange)

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(box).toOpaque(),
            retain: nil, release: nil, copyDescription: nil)

        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<CallbackBox>.fromOpaque(info).takeUnretainedValue().fire()
        }

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            [url.path] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            debounce,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
        else { return nil }

        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}

/// Holds the closure and debounces: events come in bursts,
/// and re-reading the status makes sense once everything has gone quiet.
private final class CallbackBox {
    private let debounce: TimeInterval
    private let action: () -> Void
    private let lock = NSLock()
    private var pending: DispatchWorkItem?

    init(debounce: TimeInterval, action: @escaping () -> Void) {
        self.debounce = debounce
        self.action = action
    }

    func fire() {
        lock.lock()
        pending?.cancel()
        let item = DispatchWorkItem { [action] in action() }
        pending = item
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + debounce, execute: item)
    }
}
