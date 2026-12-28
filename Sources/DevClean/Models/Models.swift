import Foundation

// MARK: - Stack / ecosystem

enum Ecosystem: String, CaseIterable, Codable, Hashable, Identifiable {
    case node, swiftPM, xcode, rust, go, python, java, dotnet, flutter, php, ruby, elixir, unity, unreal, godot, terraform, cpp, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .node: return "Node"
        case .swiftPM: return "SwiftPM"
        case .xcode: return "Xcode"
        case .rust: return "Rust"
        case .go: return "Go"
        case .python: return "Python"
        case .java: return "JVM"
        case .dotnet: return ".NET"
        case .flutter: return "Flutter"
        case .php: return "PHP"
        case .ruby: return "Ruby"
        case .elixir: return "Elixir"
        case .unity: return "Unity"
        case .unreal: return "Unreal"
        case .godot: return "Godot"
        case .terraform: return "Terraform"
        case .cpp: return "C/C++"
        case .other: return "Other"
        }
    }

    var symbol: String {
        switch self {
        case .node: return "hexagon"
        case .swiftPM, .xcode: return "swift"
        case .rust: return "gearshape.2"
        case .go: return "bolt.horizontal"
        case .python: return "chevron.left.forwardslash.chevron.right"
        case .java: return "cup.and.saucer"
        case .dotnet: return "square.grid.2x2"
        case .flutter: return "bird"
        case .php: return "curlybraces"
        case .ruby: return "diamond"
        case .elixir: return "drop"
        case .unity: return "cube"
        case .unreal, .godot: return "gamecontroller"
        case .terraform: return "cloud"
        case .cpp: return "c.square"
        case .other: return "folder"
        }
    }
}

// MARK: - Development freshness

enum ActivityLevel: Int, CaseIterable, Codable, Comparable, Identifiable {
    case active     // < 14 days
    case recent     // < 60
    case dormant    // < 180
    case stale      // < 365
    case abandoned  // >= 365

    var id: Int { rawValue }

    static func < (lhs: ActivityLevel, rhs: ActivityLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    static func from(days: Int) -> ActivityLevel {
        switch days {
        case ..<14: return .active
        case ..<60: return .recent
        case ..<180: return .dormant
        case ..<365: return .stale
        default: return .abandoned
        }
    }

    var title: String {
        switch self {
        case .active: return "Active"
        case .recent: return "Recent"
        case .dormant: return "Dormant"
        case .stale: return "Stale"
        case .abandoned: return "Abandoned"
        }
    }

    var hint: String {
        switch self {
        case .active: return "Touched this week — clean only if you want to"
        case .recent: return "Touched in the last two months"
        case .dormant: return "No changes for 2–6 months — dependencies can go"
        case .stale: return "More than six months of silence"
        case .abandoned: return "A year or more without commits"
        }
    }

    /// How aggressively we recommend cleaning (0…1).
    var cleanWeight: Double {
        switch self {
        case .active: return 0.15
        case .recent: return 0.45
        case .dormant: return 0.8
        case .stale: return 0.95
        case .abandoned: return 1.0
        }
    }

    var symbol: String {
        switch self {
        case .active: return "bolt.fill"
        case .recent: return "clock"
        case .dormant: return "moon.zzz"
        case .stale: return "hourglass"
        case .abandoned: return "archivebox"
        }
    }
}

// MARK: - Junk inside a project

/// Order matters: the higher the value, the safer it is to delete.
/// Thanks to that, `confidence >= .medium` means "medium or high".
enum CleanConfidence: Int, Codable, Comparable {
    case low    // may be part of the sources — manual only
    case medium // comes back, but needs a download from the network
    case high   // comes back with one command, delete without a second thought

    static func < (lhs: CleanConfidence, rhs: CleanConfidence) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .high: return "Safe"
        case .medium: return "Rebuildable"
        case .low: return "Careful"
        }
    }
}

// MARK: - Project layers

/// What a project's size is made of. A layer answers the question "how do I get this back".
/// The order is the order on the scale: first what comes back with a command.
enum ProjectLayer: String, CaseIterable, Codable, Hashable, Identifiable {
    case build, dependencies, source, assets, history, artifacts, environment, unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .build: return "Build"
        case .dependencies: return "Dependencies"
        case .source: return "Source"
        case .assets: return "Assets and data"
        case .history: return "Git history"
        case .artifacts: return "Builds and archives"
        case .environment: return "Editor files and logs"
        case .unknown: return "Unrecognized"
        }
    }

    /// What happens if it is deleted.
    var recovery: String {
        switch self {
        case .build: return "Rebuilds on the next build."
        case .dependencies: return "Downloads again with the install command."
        case .source: return "Your code and project settings. Can only be restored from git."
        case .assets: return "Images, models, audio, databases and datasets. No command brings them back."
        case .history: return "The .git folder. Comes back only from the server, if the project was pushed there."
        case .artifacts: return "Finished builds, archives and binaries. They may be impossible to rebuild."
        case .environment: return "Editor settings and logs. The editor recreates them, but without your settings."
        case .unknown: return "DevClean doesn't know what this is. There is no rule for these files yet."
        }
    }

    /// Comes back with a command — can be removed from projects nobody returns to.
    var isRestorable: Bool { self == .build || self == .dependencies }
}

/// A folder the walk did not open: du will add up its size.
struct PendingMeasure: Hashable, Codable {
    var url: URL
    var layer: ProjectLayer
    /// The project's top-level folder that contains this one.
    var top: String
}

struct JunkEntry: Identifiable, Hashable, Codable {
    var path: URL
    var ruleName: String        // node_modules, .build, target…
    var ecosystem: Ecosystem
    var confidence: CleanConfidence
    var restoreHint: String     // "npm install"
    var size: Int64 = 0
    var layer: ProjectLayer = .build

    var id: String { path.path }
    var name: String { path.lastPathComponent }
}

// MARK: - Git

struct GitInfo: Hashable, Codable {
    var isRepo: Bool = false
    var branch: String? = nil
    var commitCount: Int = 0
    var lastCommit: Date? = nil
    var dirtyFiles: Int = 0
    var remoteURL: String? = nil
    var ahead: Int = -1         // -1 = no upstream configured
    var stashes: Int = 0

    var hasRemote: Bool { !(remoteURL ?? "").isEmpty }
    var isEmptyRepo: Bool { isRepo && commitCount == 0 }
}

enum GitIssue: String, Identifiable, Hashable, Codable, CaseIterable {
    case noRepo
    case noCommits
    case noRemote
    case uncommitted
    case unpushed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .noRepo: return "No git repository"
        case .noCommits: return "Repository has no commits"
        case .noRemote: return "No remote repository"
        case .uncommitted: return "Uncommitted changes"
        case .unpushed: return "Unpushed commits"
        }
    }

    var advice: String {
        switch self {
        case .noRepo: return "git init && git add . && git commit -m \"init\""
        case .noCommits: return "git add . && git commit -m \"init\""
        case .noRemote: return "git remote add origin … && git push -u origin main"
        case .uncommitted: return "git add -A && git commit"
        case .unpushed: return "git push"
        }
    }

    var symbol: String {
        switch self {
        case .noRepo: return "xmark.seal"
        case .noCommits: return "tray"
        case .noRemote: return "icloud.slash"
        case .uncommitted: return "pencil.circle"
        case .unpushed: return "arrow.up.circle"
        }
    }

    /// How urgent it is: 2 means a real risk of losing code.
    var severity: Int {
        switch self {
        case .noRepo, .noCommits: return 2
        case .uncommitted: return 2
        case .noRemote: return 1
        case .unpushed: return 1
        }
    }
}

// MARK: - Project

struct DevProject: Identifiable, Hashable, Codable {
    var url: URL
    var name: String
    var ecosystems: [Ecosystem] = []
    var junk: [JunkEntry] = []
    var git = GitInfo()
    var totalSize: Int64 = 0
    var lastSourceChange: Date = .distantPast
    var sourceFileCount: Int = 0
    /// Directories the walk did not enter (too deep, or on the skip
    /// list but matching no junk rule). Their size is
    /// added through du, otherwise the project total would come out too low.
    var unmeasuredPaths: [PendingMeasure] = []
    /// Layer sizes computed by the scanner. Builds and dependencies are not here —
    /// they live in `junk` and shrink on their own after cleaning.
    var measuredLayers: [ProjectLayer: Int64] = [:]
    /// Unrecognized content by top-level folder: a hint at which rules are missing.
    /// The key "." means files in the project root.
    var unknownByTop: [String: Int64] = [:]

    var id: String { url.path }

    var junkSize: Int64 { junk.reduce(0) { $0 + $1.size } }
    var sourceSize: Int64 { max(0, totalSize - junkSize) }
    /// Layer size. Unrecognized is everything not assigned to any layer.
    func size(of layer: ProjectLayer) -> Int64 {
        switch layer {
        case .build, .dependencies:
            return junk.filter { $0.layer == layer }.reduce(0) { $0 + $1.size }
        case .unknown:
            return max(0, totalSize - junkSize - measuredLayers.values.reduce(0, +))
        default:
            return measuredLayers[layer] ?? 0
        }
    }

    /// Where most of the unrecognized content lives.
    var topUnknown: [(name: String, size: Int64)] {
        unknownByTop.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(3)
            .map { (name: $0.key == "." ? "files in the root" : $0.key, size: $0.value) }
    }

    var junkFraction: Double { totalSize > 0 ? Double(junkSize) / Double(totalSize) : 0 }

    /// Last activity = the later of the commit date and the source mtime.
    var lastActivity: Date {
        max(git.lastCommit ?? .distantPast, lastSourceChange)
    }

    var activity: ActivityLevel {
        let date = lastActivity
        guard date > .distantPast else { return .abandoned }
        return .from(days: date.daysAgo)
    }

    /// The higher, the more it pays to clean: lots of junk + untouched for long.
    var cleanScore: Double {
        Double(junkSize) * activity.cleanWeight
    }

    var issues: [GitIssue] {
        var result: [GitIssue] = []
        if !git.isRepo {
            result.append(.noRepo)
        } else if git.isEmptyRepo {
            result.append(.noCommits)
        } else {
            if !git.hasRemote { result.append(.noRemote) }
            if git.ahead > 0 { result.append(.unpushed) }
        }
        if git.dirtyFiles > 0 { result.append(.uncommitted) }
        return result
    }

    var riskScore: Int { issues.reduce(0) { $0 + $1.severity } }

    var displayPath: String {
        url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    // MARK: Findings

    /// A folder like `project-main` without .git is almost certainly an unpacked
    /// zip from GitHub, not a clone. No point keeping it: the code is in the original.
    var looksLikeDownloadedArchive: Bool {
        !git.isRepo && ProjectNaming.archiveSuffixes.contains { name.lowercased().hasSuffix($0) }
    }

    /// Filled in after scanning: a non-empty key means
    /// the project has copies in other folders.
    var duplicateKey: String? = nil

    var isDuplicate: Bool { duplicateKey != nil }

    /// A large project untouched for more than a year.
    var isAbandonedAndHeavy: Bool {
        activity == .abandoned && totalSize > 200 * 1024 * 1024
    }
}

enum ProjectNaming {

    static let archiveSuffixes = ["-main", "-master", "-develop", "-trunk", "-gh-pages"]

    /// Names that show up in every other monorepo. Treating them as
    /// copies of each other is pointless — just noise.
    static let genericNames: Set<String> = [
        "frontend", "backend", "front", "back", "app", "api", "web", "www",
        "client", "server", "mobile", "admin", "core", "docs", "site", "ios",
        "android", "test", "tests", "example", "examples", "demo", "src",
        "project", "untitled project", "new folder", "temp", "tmp", "scripts"
    ]

    /// Strip archive and copy suffixes: `app-main`, `app copy`, `app 2`, `app_old`.
    static func normalized(_ name: String) -> String {
        var result = name.lowercased().trimmingCharacters(in: .whitespaces)
        let suffixes = archiveSuffixes + [" copy", "-copy", "_copy", " 2", "-2", "_2",
                                          " old", "-old", "_old", " backup", "-backup", "_backup",
                                          " final", "-final"]
        var changed = true
        while changed {
            changed = false
            for suffix in suffixes where result.hasSuffix(suffix) && result.count > suffix.count {
                result = String(result.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        return result
    }

    /// `git@github.com:user/repo.git` and `https://github.com/user/repo` are the same address.
    static func normalizedRemote(_ remote: String) -> String {
        var result = remote.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://", "ssh://", "git://"] {
            if result.hasPrefix(prefix) { result = String(result.dropFirst(prefix.count)) }
        }
        if result.hasPrefix("git@") { result = String(result.dropFirst(4)) }
        result = result.replacingOccurrences(of: ":", with: "/")
        if result.hasSuffix(".git") { result = String(result.dropLast(4)) }
        if let at = result.firstIndex(of: "@") { result = String(result[result.index(after: at)...]) }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

// MARK: - System caches

enum CacheRisk: Int, Codable {
    case safe       // recreated locally
    case download   // has to be downloaded again
    case careful    // something needed may be lost

    var title: String {
        switch self {
        case .safe: return "Safe"
        case .download: return "Downloads again"
        case .careful: return "Careful"
        }
    }
}

struct CacheItem: Identifiable, Hashable {
    var id: String { path.path }
    var title: String
    var detail: String
    var path: URL
    var size: Int64 = 0
    var risk: CacheRisk = .safe
    var childrenOnly: Bool = false   // clean the contents, keep the directory
    var deletable: Bool = true
    var command: String? = nil       // hint: "how to do the same in the terminal"
    var children: [CacheItem] = []
}

struct CacheGroup: Identifiable, Hashable {
    var id: String
    var title: String
    var symbol: String
    var items: [CacheItem]

    var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

// MARK: - Simulators and emulators

struct SimDevice: Identifiable, Hashable {
    var udid: String
    var name: String
    var runtimeName: String
    var runtimeIdentifier: String
    var state: String
    var isAvailable: Bool
    var path: URL
    var size: Int64 = 0
    var lastBooted: Date? = nil

    var id: String { udid }
    var isBooted: Bool { state.lowercased() == "booted" }
}

struct SimRuntime: Identifiable, Hashable {
    var identifier: String
    var name: String
    var version: String
    var isAvailable: Bool
    var buildVersion: String
    var deviceCount: Int = 0
    var totalDeviceSize: Int64 = 0

    var id: String { identifier }
}

struct AndroidEmulator: Identifiable, Hashable {
    var name: String
    var path: URL
    var size: Int64 = 0
    var target: String = ""

    var id: String { path.path }
}

// MARK: - Scan stages

struct ScanStage: Identifiable, Equatable {
    enum State: Equatable { case waiting, running, done }

    var id: String
    var title: String
    var symbol: String
    var detail: String = ""
    var summary: String = ""
    var state: State = .waiting
    var fraction: Double = 0

    static let initial: [ScanStage] = [
        ScanStage(id: "projects", title: "Projects and dependencies", symbol: "folder.fill"),
        ScanStage(id: "caches", title: "Tool caches", symbol: "shippingbox.fill"),
        ScanStage(id: "docker", title: "Docker", symbol: "shippingbox.and.arrow.backward.fill"),
        ScanStage(id: "simulators", title: "Simulators", symbol: "iphone.gen3")
    ]
}

// MARK: - Git action log

struct GitActionLog: Identifiable {
    let id = UUID()
    var title: String
    var project: String
    var success: Bool
    var log: String
    var url: String?
    /// The page where the same thing is done by hand.
    var fallback: URL? = nil
    /// The same repository's SSH address — for when https was refused but this Mac is connected over SSH.
    var sshRemote: String? = nil
    /// The project folder: to repeat the action from the result window.
    var projectPath: String? = nil
}

// MARK: - Cleanup result

struct CleanupOutcome: Identifiable {
    let id = UUID()
    var freed: Int64
    var removed: Int
    var failures: [String]
    var movedToTrash: Bool
    var date = Date()
}
