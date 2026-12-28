import Foundation
import Combine

/// Menu bar icon visibility, moved out of `AppSettings` into its own object.
///
/// `MenuBarExtra` lives in the `App` body, and if that body subscribes to `AppModel`,
/// every progress tick rebuilds the whole scene — window, menu and panel.
/// The `App` body must depend on exactly one flag, not on the whole model.
@MainActor
final class MenuBarVisibility: ObservableObject {
    static let shared = MenuBarVisibility()
    @Published private(set) var isOn: Bool = true
    private init() {}

    /// Publish only real changes: an extra publish rebuilds the scene.
    func set(_ value: Bool) {
        guard value != isOn else { return }
        isOn = value
    }
}

struct AppSettings: Codable, Equatable {
    var rootPaths: [String] = []
    var maxDepth: Int = 4
    var moveToTrash: Bool = true
    var excludedNames: [String] = ["Library", "Applications", "Movies", "Music", "Pictures", ".Trash", "Parallels"]
    var includeActiveProjectsInQuickClean: Bool = false
    var showMenuBarIcon: Bool = true

    /// Folders to walk: spelled the way they are on disk, and without duplicates.
    /// The Mac disk is case-insensitive but string comparison is not: without this,
    /// "~/Projects" in settings and "~/projects" on disk gave every project twice.
    var roots: [URL] {
        var seen: Set<String> = []
        return rootPaths.map { ProjectScanner.canonical(URL(fileURLWithPath: $0)) }
            .filter { seen.insert($0.path).inserted }
    }

    static let storageKey = "DevClean.settings.v1"

    static func load() -> AppSettings {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data),
           !decoded.rootPaths.isEmpty {
            return decoded
        }
        var settings = AppSettings()
        settings.rootPaths = defaultRoots().map(\.path)
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// Look in the usual places where a developer keeps code.
    static func defaultRoots() -> [URL] {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let candidates = ["Developer", "Projects", "Code", "dev", "src", "work",
                          "repos", "Sites", "GitHub", "MyFiles", "Documents", "Desktop"]
        let fm = FileManager.default
        var found = candidates
            .map { home.appendingPathComponent($0) }
            .filter { url in
                var isDir: ObjCBool = false
                return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
            }
        if found.isEmpty { found = [home] }
        return found
    }
}
