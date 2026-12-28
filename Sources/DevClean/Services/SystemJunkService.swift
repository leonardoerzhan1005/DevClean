import Foundation

struct TrashInfo: Identifiable, Hashable {
    var url: URL
    var volume: String
    var size: Int64 = 0
    var itemCount: Int = 0

    var id: String { url.path }
}

struct SystemJunkSnapshot {
    var groups: [CacheGroup] = []
    var trashes: [TrashInfo] = []

    var groupsSize: Int64 { groups.reduce(0) { $0 + $1.size } }
    var trashSize: Int64 { trashes.reduce(0) { $0 + $1.size } }
    var trashCount: Int { trashes.reduce(0) { $0 + $1.itemCount } }
    var total: Int64 { groupsSize + trashSize }
}

enum SystemJunkService {

    /// These caches are already shown in the "Caches" section as developer tools —
    /// they must not be counted a second time.
    private static let handledElsewhere: Set<String> = [
        "Yarn", "Homebrew", "pip", "JetBrains", "CocoaPods", "deno", "electron",
        "electron-builder", "Cypress", "ms-playwright", "go-build", "pypoetry",
        "org.swift.swiftpm", "com.apple.dt.Xcode", "uv"
    ]

    static func scan(progress: @escaping (ScanProgress) -> Void) -> SystemJunkSnapshot {
        var snapshot = SystemJunkSnapshot()
        let home = URL(fileURLWithPath: NSHomeDirectory())

        progress(ScanProgress(phase: "System Junk", detail: "app caches", fraction: 0.1))
        let caches = appCaches(home: home)
        if let group = caches.apps { snapshot.groups.append(group) }
        if let group = caches.system { snapshot.groups.append(group) }

        progress(ScanProgress(phase: "System Junk", detail: "logs and crash reports", fraction: 0.4))
        if let group = logsAndReports(home: home) { snapshot.groups.append(group) }

        progress(ScanProgress(phase: "System Junk", detail: "installers in Downloads", fraction: 0.6))
        if let group = staleInstallers(home: home) { snapshot.groups.append(group) }

        progress(ScanProgress(phase: "System Junk", detail: "device backups", fraction: 0.75))
        if let group = deviceBackups(home: home) { snapshot.groups.append(group) }

        progress(ScanProgress(phase: "System Junk", detail: "trash folders", fraction: 0.9))
        snapshot.trashes = trashes()

        progress(ScanProgress(phase: "System Junk", detail: "", fraction: 1))
        return snapshot
    }

    // MARK: App caches

    private static func appCaches(home: URL) -> (apps: CacheGroup?, system: CacheGroup?) {
        let base = home.appendingPathComponent("Library/Caches")
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: base.path) else {
            return (nil, nil)
        }

        let candidates = names
            .filter { !$0.hasPrefix(".") && !handledElsewhere.contains($0) }
            .map { base.appendingPathComponent($0) }
        guard !candidates.isEmpty else { return (nil, nil) }

        let sizes = DiskSizer.sizes(of: candidates)
        let all = candidates
            .map { url -> (isApple: Bool, item: CacheItem) in
                let name = url.lastPathComponent
                let isApple = name.hasPrefix("com.apple.")
                return (isApple, CacheItem(
                    title: name,
                    detail: isApple
                        ? "macOS system service cache — restores itself"
                        : "App cache — recreated on the next launch",
                    path: url,
                    size: sizes[url.path] ?? 0,
                    risk: .safe,
                    childrenOnly: false,
                    deletable: true))
            }
            .filter { $0.item.size > 5 * 1024 * 1024 }
            .sorted { $0.item.size > $1.item.size }

        let appItems = all.filter { !$0.isApple }.map(\.item)
        let systemItems = all.filter(\.isApple).map(\.item)

        return (
            appItems.isEmpty ? nil : CacheGroup(id: "app-caches", title: "App caches",
                                                symbol: "app.badge.checkmark", items: appItems),
            systemItems.isEmpty ? nil : CacheGroup(id: "system-caches", title: "System service caches",
                                                   symbol: "gearshape.2.fill", items: systemItems)
        )
    }

    // MARK: Logs

    private static func logsAndReports(home: URL) -> CacheGroup? {
        let specs: [(String, String, String)] = [
            ("Library/Logs", "App logs", "Logs written by apps. Needed only when investigating a specific crash."),
            ("Library/Application Support/CrashReporter", "Crash reports", "Local crash reports."),
            ("Library/Logs/DiagnosticReports", "Diagnostics", "System reports about process crashes."),
            ("Library/Developer/Xcode/iOS Device Logs", "iOS device logs", "Saved logs of connected devices.")
        ]
        let urls = specs.map { home.appendingPathComponent($0.0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else { return nil }

        let sizes = DiskSizer.sizes(of: urls)
        let items = specs.compactMap { spec -> CacheItem? in
            let url = home.appendingPathComponent(spec.0)
            guard let size = sizes[url.path], size > 0 else { return nil }
            return CacheItem(title: spec.1, detail: spec.2, path: url,
                             size: size, risk: .safe, childrenOnly: true, deletable: true)
        }
        guard !items.isEmpty else { return nil }
        return CacheGroup(id: "logs", title: "Logs and crash reports",
                          symbol: "doc.text.magnifyingglass", items: items)
    }

    // MARK: Old installers

    private static func staleInstallers(home: URL) -> CacheGroup? {
        let downloads = home.appendingPathComponent("Downloads")
        let extensions: Set<String> = ["dmg", "pkg", "iso", "mpkg"]
        let threshold = Date(timeIntervalSinceNow: -30 * 86400)

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: downloads,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return nil }

        let items = entries.compactMap { url -> CacheItem? in
            guard extensions.contains(url.pathExtension.lowercased()) else { return nil }
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            guard let modified = values?.contentModificationDate, modified < threshold,
                  let size = values?.fileSize, size > 0 else { return nil }
            return CacheItem(title: url.lastPathComponent,
                             detail: "Downloaded \(modified.relativeText) — the app is surely installed already",
                             path: url,
                             size: Int64(size),
                             risk: .download,
                             childrenOnly: false,
                             deletable: true)
        }.sorted { $0.size > $1.size }

        guard !items.isEmpty else { return nil }
        return CacheGroup(id: "installers", title: "Installers in Downloads",
                          symbol: "arrow.down.circle.fill", items: items)
    }

    // MARK: Device backups

    private static func deviceBackups(home: URL) -> CacheGroup? {
        let base = home.appendingPathComponent("Library/Application Support/MobileSync/Backup")
        guard FileManager.default.fileExists(atPath: base.path) else { return nil }
        let children = DiskSizer.childSizes(of: base).filter { $0.size > 0 }
        guard !children.isEmpty else { return nil }

        let items = children.map { child in
            CacheItem(title: child.url.lastPathComponent,
                      detail: "iPhone or iPad backup. Deleted permanently — make sure there is a copy in iCloud.",
                      path: child.url,
                      size: child.size,
                      risk: .careful,
                      childrenOnly: false,
                      deletable: true)
        }
        return CacheGroup(id: "device-backups", title: "Device backups",
                          symbol: "iphone.and.arrow.forward", items: items)
    }

    // MARK: Trash folders

    static func trashes() -> [TrashInfo] {
        let fm = FileManager.default
        var result: [TrashInfo] = []

        let home = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".Trash")
        if fm.fileExists(atPath: home.path) {
            result.append(TrashInfo(url: home, volume: "Main disk"))
        }

        // Trash folders of external volumes: /Volumes/<volume>/.Trashes/<uid>
        let uid = String(getuid())
        if let volumes = try? fm.contentsOfDirectory(atPath: "/Volumes") {
            for volume in volumes {
                let candidate = URL(fileURLWithPath: "/Volumes/\(volume)/.Trashes/\(uid)")
                if fm.fileExists(atPath: candidate.path) {
                    result.append(TrashInfo(url: candidate, volume: volume))
                }
            }
        }

        guard !result.isEmpty else { return [] }
        let sizes = DiskSizer.sizes(of: result.map(\.url), useCache: false)
        for index in result.indices {
            result[index].size = sizes[result[index].url.path] ?? 0
            result[index].itemCount = (try? fm.contentsOfDirectory(atPath: result[index].url.path))?.count ?? 0
        }
        return result.filter { $0.itemCount > 0 }
    }

    /// Emptying the Trash is the only action in the app that
    /// cannot be undone. Called only from a confirmation dialog.
    static func empty(_ trash: TrashInfo) -> (removed: Int, failures: [String]) {
        let fm = FileManager.default
        var removed = 0
        var failures: [String] = []
        guard let entries = try? fm.contentsOfDirectory(at: trash.url,
                                                        includingPropertiesForKeys: nil,
                                                        options: []) else { return (0, []) }
        for entry in entries {
            do {
                try fm.removeItem(at: entry)
                removed += 1
            } catch {
                failures.append("\(entry.lastPathComponent): \(error.localizedDescription)")
            }
        }
        return (removed, failures)
    }
}
