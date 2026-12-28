import Foundation

/// Fast directory size calculation. We run `du -sk` in batches, which is orders of magnitude
/// faster than walking node_modules with FileManager.
enum DiskSizer {

    /// Sizes for a set of paths. What the cache knows is taken from there,
    /// the rest is measured with `du`, spreading the paths over several parallel processes.
    static func sizes(of urls: [URL], useCache: Bool = true) -> [String: Int64] {
        var result: [String: Int64] = [:]
        guard !urls.isEmpty else { return result }

        let cache = SizeCache.shared
        var mtimes: [String: Date?] = [:]
        var pending: [String] = []

        for url in urls {
            let path = url.path
            guard result[path] == nil, mtimes[path] == nil else { continue }
            let mtime = SizeCache.modificationDate(of: path)
            mtimes[path] = mtime
            if useCache, let hit = cache.cached(for: path, directoryModified: mtime) {
                result[path] = hit
            } else {
                pending.append(path)
            }
        }
        guard !pending.isEmpty else { return result }

        let chunks = pending.chunked(into: parallelChunkSize(for: pending.count))
        let lock = NSLock()
        var measured: [String: Int64] = [:]

        DispatchQueue.concurrentPerform(iterations: chunks.count) { index in
            let partial = measure(chunks[index])
            lock.lock()
            measured.merge(partial) { current, _ in current }
            lock.unlock()
        }

        for path in pending {
            let size = measured[path] ?? 0
            result[path] = size
            if useCache, size > 0 {
                cache.store(path: path, size: size, directoryModified: mtimes[path] ?? nil)
            }
        }
        cache.save()
        return result
    }

    /// The batch size is chosen so the work really spreads across the cores.
    /// A fixed 60 paths meant one process for the whole cache list —
    /// that is, a fully sequential walk.
    static func parallelChunkSize(for count: Int) -> Int {
        guard count > 1 else { return 1 }
        let lanes = min(ProcessInfo.processInfo.activeProcessorCount, 8)
        let byLanes = Int((Double(count) / Double(lanes)).rounded(.up))
        return max(1, min(60, byLanes))
    }

    /// One `du -sk` run for a batch of paths.
    static func measure(_ paths: [String]) -> [String: Int64] {
        var result: [String: Int64] = [:]
        guard !paths.isEmpty else { return result }
        let res = Shell.run("/usr/bin/du", ["-sk"] + paths, timeout: 900)
        // du prints "<kb>\t<path>" lines to stdout even on partial errors
        for line in res.out.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let kb = Int64(line[line.startIndex..<tab].trimmingCharacters(in: .whitespaces)) ?? 0
            result[String(line[line.index(after: tab)...])] = kb * 1024
        }
        // Paths du did not return (no permission / gone) count as zero,
        // so the UI does not show "unknown".
        for path in paths where result[path] == nil { result[path] = 0 }
        return result
    }

    static func size(of url: URL) -> Int64 {
        sizes(of: [url])[url.path] ?? 0
    }

    /// The size of a directory and all its direct children in one pass.
    /// `du -d 1` prints a line for every subdirectory and a total for the path itself —
    /// half the cost of measuring the parent first and then the children.
    static func treeSizes(of url: URL, depth: Int = 1) -> [String: Int64] {
        var result: [String: Int64] = [:]
        let res = Shell.run("/usr/bin/du", ["-k", "-d", String(depth), url.path], timeout: 900)
        for line in res.out.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let kb = Int64(line[line.startIndex..<tab].trimmingCharacters(in: .whitespaces)) ?? 0
            result[String(line[line.index(after: tab)...])] = kb * 1024
        }
        return result
    }

    /// The size of a directory with a per-child breakdown — in one pass and with the cache.
    /// Used where the UI shows both a total and an expandable list:
    /// DerivedData, DeviceSupport, Gradle distributions.
    static func expandedSizes(of url: URL) -> (total: Int64, children: [(url: URL, size: Int64)]) {
        let cache = SizeCache.shared
        let mtime = SizeCache.modificationDate(of: url.path)
        let children = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])) ?? []

        if let total = cache.cached(for: url.path, directoryModified: mtime) {
            return (total, childSizes(of: url, knownSizes: sizes(of: children)))
        }

        let tree = treeSizes(of: url, depth: 1)
        let total = tree[url.path] ?? 0
        cache.store(path: url.path, size: total, directoryModified: mtime)
        for child in children where (tree[child.path] ?? 0) > 0 {
            cache.store(path: child.path,
                        size: tree[child.path] ?? 0,
                        directoryModified: SizeCache.modificationDate(of: child.path))
        }
        cache.save()

        let listed = children
            .map { ($0, tree[$0.path] ?? 0) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        return (total, listed)
    }

    /// A path's direct subdirectories with their sizes — for expandable rows
    /// (DerivedData, DeviceSupport, Archives).
    static func childSizes(of url: URL, knownSizes: [String: Int64]? = nil) -> [(url: URL, size: Int64)] {
        let children = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles])) ?? []
        guard !children.isEmpty else { return [] }
        let map = knownSizes ?? sizes(of: children)
        return children
            .map { ($0, map[$0.path] ?? 0) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
    }
}

struct VolumeInfo: Equatable {
    var total: Int64 = 0
    var free: Int64 = 0
    var name: String = "Macintosh HD"

    var used: Int64 { max(0, total - free) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> VolumeInfo {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeNameKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys) else { return VolumeInfo() }
        return VolumeInfo(
            total: Int64(values.volumeTotalCapacity ?? 0),
            free: values.volumeAvailableCapacityForImportantUsage ?? 0,
            name: values.volumeName ?? "Macintosh HD"
        )
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}

extension Locale {
    /// The interface is written in English, so dates and sizes are formatted the same way
    /// whatever the system language is.
    static let ui = Locale(identifier: "en_US")
}

extension Int64 {
    /// "12.4 GB"
    var formattedBytes: String {
        if self <= 0 { return "0 KB" }
        return formatted(.byteCount(style: .file, allowedUnits: [.kb, .mb, .gb, .tb]).locale(.ui))
            .replacingOccurrences(of: "kB", with: "KB")
    }
}

extension Date {
    var daysAgo: Int {
        max(0, Calendar.current.dateComponents([.day], from: self, to: Date()).day ?? 0)
    }

    /// "3 days ago", "8 months ago"
    var relativeText: String {
        let d = daysAgo
        switch d {
        case 0: return "today"
        case 1: return "yesterday"
        case 2...30: return "\(d) days ago"
        case 31...364: return plural(max(1, d / 30), "month", "months") + " ago"
        default: return plural(max(1, d / 365), "year", "years") + " ago"
        }
    }
}

/// "1 file", "3 files"
func plural(_ n: Int, _ one: String, _ many: String) -> String {
    "\(n) \(n == 1 ? one : many)"
}
