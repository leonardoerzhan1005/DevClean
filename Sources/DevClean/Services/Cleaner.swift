import Foundation
import AppKit

enum Cleaner {

    struct Target {
        var url: URL
        var size: Int64
        var childrenOnly: Bool = false
        var label: String = ""
    }

    /// Deletion. By default — to the Trash: everything is reversible, and that is the main
    /// safeguard against "oops, there was more than dependencies in there".
    static func remove(_ targets: [Target],
                       toTrash: Bool,
                       progress: @escaping (Int, Int, String) -> Void) -> CleanupOutcome {
        let fm = FileManager.default
        var freed: Int64 = 0
        var removed = 0
        var failures: [String] = []

        let expanded: [Target] = targets.flatMap { target -> [Target] in
            guard target.childrenOnly else { return [target] }
            let children = (try? fm.contentsOfDirectory(at: target.url,
                                                        includingPropertiesForKeys: nil,
                                                        options: [])) ?? []
            if children.isEmpty { return [] }
            // The size is split evenly — accurate enough for the report.
            let share = target.size / Int64(max(1, children.count))
            return children.map { Target(url: $0, size: share, childrenOnly: false, label: target.label) }
        }

        for (index, target) in expanded.enumerated() {
            progress(index + 1, expanded.count, target.url.lastPathComponent)
            guard fm.fileExists(atPath: target.url.path) else { continue }
            do {
                if toTrash {
                    var resulting: NSURL?
                    try fm.trashItem(at: target.url, resultingItemURL: &resulting)
                } else {
                    try fm.removeItem(at: target.url)
                }
                freed += target.size
                removed += 1
            } catch {
                let name = target.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
                failures.append("\(name): \(error.localizedDescription)")
            }
        }

        return CleanupOutcome(freed: freed, removed: removed, failures: failures, movedToTrash: toTrash)
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func openInTerminal(_ url: URL) {
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal,
                                configuration: NSWorkspace.OpenConfiguration())
    }
}
