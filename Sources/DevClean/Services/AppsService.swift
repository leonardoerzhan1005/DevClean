import Foundation

struct InstalledApp: Identifiable, Hashable {
    var url: URL
    var name: String
    var bundleID: String
    var version: String
    var size: Int64 = 0
    var lastUsed: Date? = nil
    /// true — the date comes not from Spotlight but from an indirect sign
    /// (when the app last wrote its preferences).
    var lastUsedIsApproximate = false
    var leftovers: [AppLeftover] = []

    var id: String { url.path }
    var leftoversSize: Int64 { leftovers.reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { size + leftoversSize }
    var isUserInstalled: Bool { !url.path.hasPrefix("/System/") }
    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

struct AppLeftover: Identifiable, Hashable {
    var url: URL
    var kind: String          // "Preferences", "Cache", "Container"…
    var size: Int64 = 0

    var id: String { url.path }
    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

/// Leftover from an app that is no longer on disk.
struct OrphanLeftover: Identifiable, Hashable {
    var bundleID: String
    var items: [AppLeftover]

    var id: String { bundleID }
    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

struct AppsSnapshot {
    var apps: [InstalledApp] = []
    var orphans: [OrphanLeftover] = []

    var totalSize: Int64 { apps.reduce(0) { $0 + $1.size } }
    var orphansSize: Int64 { orphans.reduce(0) { $0 + $1.size } }
}

enum AppsService {

    private struct LeftoverLocation {
        let relativePath: String
        let kind: String
        let matchesBundleID: Bool   // otherwise we match by app name
        let suffix: String
    }

    private static let locations: [LeftoverLocation] = [
        .init(relativePath: "Library/Application Support", kind: "Data", matchesBundleID: true, suffix: ""),
        .init(relativePath: "Library/Application Support", kind: "Data", matchesBundleID: false, suffix: ""),
        .init(relativePath: "Library/Caches", kind: "Cache", matchesBundleID: true, suffix: ""),
        .init(relativePath: "Library/Caches", kind: "Cache", matchesBundleID: false, suffix: ""),
        .init(relativePath: "Library/Containers", kind: "Container", matchesBundleID: true, suffix: ""),
        .init(relativePath: "Library/Preferences", kind: "Preferences", matchesBundleID: true, suffix: ".plist"),
        .init(relativePath: "Library/Saved Application State", kind: "Window state", matchesBundleID: true, suffix: ".savedState"),
        .init(relativePath: "Library/HTTPStorages", kind: "Network storage", matchesBundleID: true, suffix: ""),
        .init(relativePath: "Library/WebKit", kind: "WebKit", matchesBundleID: true, suffix: ""),
        .init(relativePath: "Library/Logs", kind: "Logs", matchesBundleID: false, suffix: ""),
        .init(relativePath: "Library/Cookies", kind: "Cookies", matchesBundleID: true, suffix: ".binarycookies")
    ]

    /// Directories where we look for orphaned leftovers.
    private static let orphanScanPaths = [
        ("Library/Application Support", "Data"),
        ("Library/Caches", "Cache"),
        ("Library/Containers", "Container"),
        ("Library/Saved Application State", "Window state"),
        ("Library/HTTPStorages", "Network storage"),
        ("Library/Preferences", "Preferences")
    ]

    // MARK: Scanning

    /// `onApps` is called as soon as the apps themselves and their sizes are known.
    /// Finding the related files takes just as long again, and there is no point
    /// keeping the screen empty for that.
    static func scan(progress: @escaping (ScanProgress) -> Void,
                     onApps: (([InstalledApp]) -> Void)? = nil) -> AppsSnapshot {
        progress(ScanProgress(phase: "Apps", detail: "reading bundles", fraction: 0.05))
        var apps = discoverApps()
        guard !apps.isEmpty else { return AppsSnapshot() }

        progress(ScanProgress(phase: "Apps", detail: "measuring sizes", fraction: 0.25))
        let sizes = DiskSizer.sizes(of: apps.map(\.url))
        for index in apps.indices { apps[index].size = sizes[apps[index].url.path] ?? 0 }

        progress(ScanProgress(phase: "Apps", detail: "asking Spotlight", fraction: 0.45))
        let usage = lastUsedDates(for: apps.map(\.url))
        for index in apps.indices {
            if let exact = usage[apps[index].url.path] ?? nil {
                apps[index].lastUsed = exact
            } else if let approximate = approximateLastUse(bundleID: apps[index].bundleID) {
                apps[index].lastUsed = approximate
                apps[index].lastUsedIsApproximate = true
            }
        }

        onApps?(apps.sorted { $0.size > $1.size })

        progress(ScanProgress(phase: "Apps", detail: "looking for related files", fraction: 0.6))
        let installedIDs = Set(apps.map(\.bundleID).filter { !$0.isEmpty })
        var allLeftovers: [URL] = []
        for index in apps.indices {
            apps[index].leftovers = leftovers(for: apps[index])
            allLeftovers.append(contentsOf: apps[index].leftovers.map(\.url))
        }

        progress(ScanProgress(phase: "Apps", detail: "looking for leftovers of removed apps", fraction: 0.75))
        var orphans = findOrphans(installedIDs: installedIDs)

        let orphanURLs = orphans.flatMap { $0.items.map(\.url) }
        let leftoverSizes = DiskSizer.sizes(of: allLeftovers + orphanURLs)
        for index in apps.indices {
            for item in apps[index].leftovers.indices {
                apps[index].leftovers[item].size = leftoverSizes[apps[index].leftovers[item].url.path] ?? 0
            }
        }
        for index in orphans.indices {
            for item in orphans[index].items.indices {
                orphans[index].items[item].size = leftoverSizes[orphans[index].items[item].url.path] ?? 0
            }
        }
        orphans = orphans.filter { $0.size > 0 }.sorted { $0.size > $1.size }

        progress(ScanProgress(phase: "Apps", detail: "", fraction: 1))
        return AppsSnapshot(apps: apps.sorted { $0.size > $1.size }, orphans: orphans)
    }

    private static func discoverApps() -> [InstalledApp] {
        let fm = FileManager.default
        let roots = ["/Applications",
                     NSHomeDirectory() + "/Applications",
                     "/Applications/Utilities"].map { URL(fileURLWithPath: $0) }

        var result: [InstalledApp] = []
        var seen: Set<String> = []

        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(at: root,
                                                            includingPropertiesForKeys: nil,
                                                            options: [.skipsHiddenFiles]) else { continue }
            for entry in entries where entry.pathExtension == "app" {
                guard !seen.contains(entry.path) else { continue }
                seen.insert(entry.path)
                guard let bundle = Bundle(url: entry) else { continue }
                let info = bundle.infoDictionary ?? [:]
                let name = (info["CFBundleDisplayName"] as? String)
                    ?? (info["CFBundleName"] as? String)
                    ?? entry.deletingPathExtension().lastPathComponent
                result.append(InstalledApp(
                    url: entry,
                    name: name,
                    bundleID: bundle.bundleIdentifier ?? "",
                    version: (info["CFBundleShortVersionString"] as? String)
                        ?? (info["CFBundleVersion"] as? String) ?? ""
                ))
            }
        }
        return result
    }

    /// `mdls` prints one line per file in the same order — this lets us
    /// ask about a hundred apps in a single run.
    static func lastUsedDates(for urls: [URL]) -> [String: Date?] {
        var result: [String: Date?] = [:]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for chunk in urls.chunked(into: 60) {
            let output = Shell.run("/usr/bin/mdls",
                                   ["-name", "kMDItemLastUsedDate"] + chunk.map(\.path),
                                   timeout: 90)
            let lines = output.out.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("kMDItemLastUsedDate") }
            for (index, line) in lines.enumerated() where index < chunk.count {
                let value = line.replacingOccurrences(of: "kMDItemLastUsedDate", with: "")
                    .replacingOccurrences(of: "=", with: "")
                    .trimmingCharacters(in: .whitespaces)
                result[chunk[index].path] = value == "(null)" ? nil : formatter.date(from: value)
            }
        }
        return result
    }

    /// Spotlight returns kMDItemLastUsedDate for far from every app.
    /// An app that is in use almost always touches its preferences or
    /// window state — we use those to estimate when it was last opened.
    static func approximateLastUse(bundleID: String) -> Date? {
        guard !bundleID.isEmpty else { return nil }
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let candidates = [
            "Library/Preferences/\(bundleID).plist",
            "Library/Saved Application State/\(bundleID).savedState",
            "Library/Containers/\(bundleID)",
            "Library/HTTPStorages/\(bundleID)"
        ].map { home.appendingPathComponent($0) }

        let dates = candidates.compactMap { url -> Date? in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
            return attributes[.modificationDate] as? Date
        }
        return dates.max()
    }

    static func leftovers(for app: InstalledApp) -> [AppLeftover] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let fm = FileManager.default
        var result: [AppLeftover] = []
        var seen: Set<String> = []

        for location in locations {
            let base = home.appendingPathComponent(location.relativePath)
            let token = location.matchesBundleID ? app.bundleID : app.name
            guard !token.isEmpty else { continue }
            let candidate = base.appendingPathComponent(token + location.suffix)
            guard fm.fileExists(atPath: candidate.path), !seen.contains(candidate.path) else { continue }
            seen.insert(candidate.path)
            result.append(AppLeftover(url: candidate, kind: location.kind))
        }
        return result
    }

    private static func findOrphans(installedIDs: Set<String>) -> [OrphanLeftover] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let fm = FileManager.default
        var grouped: [String: [AppLeftover]] = [:]

        for (relative, kind) in orphanScanPaths {
            let base = home.appendingPathComponent(relative)
            guard let entries = try? fm.contentsOfDirectory(atPath: base.path) else { continue }
            for entry in entries {
                var identifier = entry
                for suffix in [".savedState", ".plist", ".binarycookies"] where identifier.hasSuffix(suffix) {
                    identifier = String(identifier.dropLast(suffix.count))
                }
                guard isBundleIdentifier(identifier),
                      isOrphan(identifier, installedIDs: installedIDs) else { continue }
                grouped[identifier, default: []].append(
                    AppLeftover(url: base.appendingPathComponent(entry), kind: kind))
            }
        }

        return grouped.map { OrphanLeftover(bundleID: $0.key, items: $0.value) }
    }

    /// Developer tool caches live at the same paths but are not app
    /// leftovers — the "Caches" section shows them.
    private static let notAnApp: Set<String> = [
        "org.swift.swiftpm", "com.apple.dt.Xcode", "org.swift.swiftdriver"
    ]

    /// The owner may still be around: `com.foo.bar.ShipIt` is the updater's working directory
    /// for the installed `com.foo.bar`, not a leftover of a removed app.
    static func isOrphan(_ identifier: String, installedIDs: Set<String>) -> Bool {
        if identifier.hasPrefix("com.apple.") { return false }
        if notAnApp.contains(identifier) { return false }
        if installedIDs.contains(identifier) { return false }

        var parts = identifier.split(separator: ".").map(String.init)
        while parts.count > 2 {
            parts.removeLast()
            if installedIDs.contains(parts.joined(separator: ".")) { return false }
        }
        return true
    }

    /// `com.company.app` — yes. `Blender`, `Animoji`, `Yandex.Disk.2` — no.
    static func isBundleIdentifier(_ value: String) -> Bool {
        let parts = value.split(separator: ".")
        guard parts.count >= 3 else { return false }
        guard !value.hasPrefix("."), !value.hasSuffix(".") else { return false }
        // Reverse DNS starts with a lowercase top-level domain.
        guard let first = parts.first,
              first.allSatisfy({ $0.isLowercase || $0.isNumber }),
              first.count >= 2 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func isRunning(_ app: InstalledApp) -> Bool {
        guard !app.bundleID.isEmpty else { return false }
        return !NSRunningApplicationBridge.running(withBundleIdentifier: app.bundleID).isEmpty
    }
}

import AppKit

enum NSRunningApplicationBridge {
    static func running(withBundleIdentifier identifier: String) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
    }
}
