import Foundation

/// An app launched from Finder gets a trimmed PATH — it has neither
/// Homebrew nor the user's directories. We look for the tools ourselves.
enum ToolLocator {

    private static var cache: [String: String?] = [:]
    private static let lock = NSLock()

    static func path(for tool: String) -> String? {
        lock.lock()
        if let cached = cache[tool] { lock.unlock(); return cached }
        lock.unlock()

        let candidates = [
            "/opt/homebrew/bin/", "/usr/local/bin/", "/usr/bin/", "/bin/",
            NSHomeDirectory() + "/.local/bin/",
            NSHomeDirectory() + "/bin/",
            "/opt/homebrew/sbin/", "/usr/sbin/"
        ]
        var found: String? = candidates
            .map { $0 + tool }
            .first { FileManager.default.isExecutableFile(atPath: $0) }

        if found == nil {
            // Last resort — ask the login shell, it knows the user's PATH.
            let result = Shell.run("/bin/zsh", ["-lc", "command -v \(tool)"], timeout: 12)
            let output = result.trimmedOut
            if result.ok, !output.isEmpty, FileManager.default.isExecutableFile(atPath: output) {
                found = output
            }
        }

        lock.lock(); cache[tool] = found; lock.unlock()
        return found
    }

    static func isAvailable(_ tool: String) -> Bool { path(for: tool) != nil }

    static func resetCache() {
        lock.lock(); cache.removeAll(); lock.unlock()
    }
}
