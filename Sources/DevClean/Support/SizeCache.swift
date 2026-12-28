import Foundation

/// Directory size cache between launches.
///
/// The key is the path, validity is determined by the directory's own mtime. For `node_modules`,
/// `.build`, `target` and package manager caches that is enough: their mtime
/// changes on install, build or cleanup. Plus a TTL, so that a slow
/// "creep" in size inside an unchanged directory does not live forever.
final class SizeCache: @unchecked Sendable {

    static let shared = SizeCache()

    struct Entry: Codable {
        var size: Int64
        var directoryModified: Date
        var measuredAt: Date
    }

    private var entries: [String: Entry] = [:]
    private let lock = NSLock()
    private let ttl: TimeInterval = 7 * 24 * 3600
    private var dirty = false

    private lazy var storeURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("DevClean", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("size-cache.json")
    }()

    private init() { load() }

    // MARK: Reading and writing

    /// The current size from the cache, or nil if it has to be measured again.
    func cached(for path: String, directoryModified: Date?) -> Int64? {
        guard let directoryModified else { return nil }
        lock.lock(); defer { lock.unlock() }
        guard let entry = entries[path] else { return nil }
        // The tolerance is just enough to survive rounding in JSON serialization,
        // and no more: a change to the directory within the same second must reset the cache.
        guard abs(entry.directoryModified.timeIntervalSince(directoryModified)) < 0.0005 else { return nil }
        guard Date().timeIntervalSince(entry.measuredAt) < ttl else { return nil }
        return entry.size
    }

    func store(path: String, size: Int64, directoryModified: Date?) {
        guard let directoryModified else { return }
        lock.lock(); defer { lock.unlock() }
        entries[path] = Entry(size: size, directoryModified: directoryModified, measuredAt: Date())
        dirty = true
    }

    func forget(paths: [String]) {
        lock.lock(); defer { lock.unlock() }
        for path in paths { entries.removeValue(forKey: path) }
        dirty = true
    }

    func removeAll() {
        lock.lock()
        entries.removeAll()
        dirty = true
        lock.unlock()
        save()
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return entries.count
    }

    // MARK: Disk

    func save() {
        lock.lock()
        guard dirty else { lock.unlock(); return }
        // Don't let the file grow forever: keep the freshest entries.
        if entries.count > 8000 {
            let keep = entries.sorted { $0.value.measuredAt > $1.value.measuredAt }.prefix(6000)
            entries = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        let snapshot = entries
        dirty = false
        lock.unlock()

        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else { return }
        entries = decoded
    }

    /// The directory's mtime — one file system call, cheaper than a full walk.
    static func modificationDate(of path: String) -> Date? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        return attrs[.modificationDate] as? Date
    }
}
