import Foundation

struct BigFile: Identifiable, Hashable {
    var url: URL
    var size: Int64
    var modified: Date

    var id: String { url.path }
    var name: String { url.lastPathComponent }
    var category: DiskCategory { DiskCategory.forFile(url.lastPathComponent) }
    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
    var folder: String {
        url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }

    /// The file sits inside a build directory — the "Projects" section already counts it.
    /// Showing these mixed in with real findings makes no sense.
    var isInsideBuildOutput: Bool {
        let markers: Set<String> = ["build", "dist", "out", "obj", "bin", ".dart_tool",
                                    "DerivedData", "target", "node_modules", "Pods", ".build"]
        return url.pathComponents.dropLast().contains { markers.contains($0) }
    }
}

enum BigFilesService {

    /// We look for large files without entering dependencies and system libraries —
    /// those are clear anyway, and walking them would take minutes.
    private static let script = """
    find "$1" \
      -type d \\( -name node_modules -o -name .git -o -name Library -o -name .build \
                 -o -name Pods -o -name target -o -name .venv -o -name venv \
                 -o -name .gradle -o -name vendor -o -name __pycache__ \
                 -o -name .Trash -o -name DerivedData \\) -prune -o \
      -type f -size +"$2"M -print0 2>/dev/null \
    | xargs -0 stat -f '%z|%m|%N' 2>/dev/null
    """

    static func scan(roots: [URL],
                     minimumMegabytes: Int,
                     progress: @escaping (ScanProgress) -> Void,
                     onPartial: (([BigFile]) -> Void)? = nil) -> [BigFile] {
        guard !roots.isEmpty else { return [] }

        var result: [BigFile] = []
        var seen: Set<String> = []
        let lock = NSLock()
        var done = 0

        // Roots are independent — we walk them concurrently and hand over what is found right away.
        DispatchQueue.concurrentPerform(iterations: roots.count) { index in
            let root = roots[index]
            let output = Shell.sh(script, [root.path, String(minimumMegabytes)], timeout: 900)
            let found = output.out.split(separator: "\n").compactMap { parse(String($0)) }

            lock.lock()
            for file in found where !seen.contains(file.id) {
                seen.insert(file.id)
                result.append(file)
            }
            done += 1
            result.sort { $0.size > $1.size }
            let snapshot = result
            let progressValue = Double(done) / Double(roots.count)
            lock.unlock()

            progress(ScanProgress(phase: "Large Files",
                                  detail: root.lastPathComponent,
                                  fraction: progressValue))
            onPartial?(snapshot)
        }

        progress(ScanProgress(phase: "Large Files", detail: "", fraction: 1))
        return result.sorted { $0.size > $1.size }
    }

    /// A line like `1150695523|1787255454|/path/to/file`.
    /// The path may contain "|", so we split only on the first two separators.
    static func parse(_ line: String) -> BigFile? {
        let parts = line.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3,
              let size = Int64(parts[0]),
              let seconds = TimeInterval(parts[1]),
              size > 0 else { return nil }
        let path = String(parts[2])
        guard !path.isEmpty else { return nil }
        return BigFile(url: URL(fileURLWithPath: path),
                       size: size,
                       modified: Date(timeIntervalSince1970: seconds))
    }
}
