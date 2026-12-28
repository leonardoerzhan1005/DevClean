import Foundation

/// Parses the unified diff produced by `git diff`.
///
/// The file preamble (`diff --git`, `index`, `---`, `+++`) is kept verbatim:
/// the patch for staging a single hunk is built from it, and any liberty
/// in the header there means "error: corrupt patch".
enum GitDiffParser {

    static func parse(_ raw: String, fallbackPath: String? = nil) -> [GitFileDiff] {
        var files: [GitFileDiff] = []
        var current: GitFileDiff? = nil
        var hunk: GitHunk? = nil
        var oldLine = 0
        var newLine = 0
        var lineIndex = 0

        func closeHunk() {
            if let open = hunk { current?.hunks.append(open) }
            hunk = nil
        }
        func closeFile() {
            closeHunk()
            if var file = current {
                if file.path.isEmpty, let fallbackPath { file.path = fallbackPath }
                files.append(file)
            }
            current = nil
        }

        // A trailing newline yields an empty element — it is not a diff line.
        var lines = raw.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }

        for line in lines {
            if line.hasPrefix("diff --git ") {
                closeFile()
                current = GitFileDiff(path: fallbackPath ?? "", preamble: [line])
                lineIndex = 0
                continue
            }

            if current == nil {
                // A diff without a `diff --git` header comes from `--no-index`.
                guard line.hasPrefix("--- ") || line.hasPrefix("@@") else { continue }
                current = GitFileDiff(path: fallbackPath ?? "", preamble: [])
                lineIndex = 0
            }

            if line.hasPrefix("@@") {
                closeHunk()
                guard let parsed = parseHunkHeader(line) else { continue }
                oldLine = parsed.oldStart
                newLine = parsed.newStart
                var next = parsed
                next.index = (current?.hunks.count ?? 0)
                hunk = next
                continue
            }

            if hunk == nil {
                // Everything before the first @@ is the preamble.
                if line.hasPrefix("Binary files") || line.hasPrefix("GIT binary patch") {
                    current?.isBinary = true
                }
                if line.hasPrefix("--- "), let parsed = path(from: line) { current?.originalPath = parsed }
                if line.hasPrefix("+++ "), let parsed = path(from: line) { current?.path = parsed }
                if line.hasPrefix("rename from ") {
                    current?.originalPath = String(line.dropFirst("rename from ".count))
                }
                if line.hasPrefix("rename to ") {
                    current?.path = String(line.dropFirst("rename to ".count))
                }
                current?.preamble.append(line)
                continue
            }

            // Hunk lines.
            let kind: GitDiffLineKind
            var text = String(line.dropFirst())
            switch line.first {
            case "+": kind = .addition
            case "-": kind = .deletion
            case " ": kind = .context
            case "\\": kind = .noNewline; text = String(line.dropFirst(2))
            case nil:
                // An empty line in a patch is a context line whose leading space
                // git did not print (some tools do that). Treat it as empty
                // context.
                kind = .context
                text = ""
            default:
                // The start of the next section, which we don't care about.
                continue
            }

            var entry = GitDiffLine(kind: kind, text: text, index: lineIndex)
            lineIndex += 1
            switch kind {
            case .context:
                entry.oldLine = oldLine; entry.newLine = newLine
                oldLine += 1; newLine += 1
            case .deletion:
                entry.oldLine = oldLine; oldLine += 1
            case .addition:
                entry.newLine = newLine; newLine += 1
            case .noNewline:
                break
            }
            hunk?.lines.append(entry)
        }

        closeFile()
        return files
    }

    /// `@@ -12,7 +12,9 @@ func foo()`
    static func parseHunkHeader(_ line: String) -> GitHunk? {
        guard let range = line.range(of: "@@", options: [], range: line.index(line.startIndex, offsetBy: 2)..<line.endIndex) else {
            return nil
        }
        let numbers = line[line.index(line.startIndex, offsetBy: 2)..<range.lowerBound]
            .trimmingCharacters(in: .whitespaces)
        let heading = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)

        var old = (start: 0, count: 1)
        var new = (start: 0, count: 1)
        for token in numbers.split(separator: " ") {
            let body = token.dropFirst()
            let parts = body.split(separator: ",")
            let start = Int(parts.first ?? "") ?? 0
            let count = parts.count > 1 ? (Int(parts[1]) ?? 1) : 1
            if token.hasPrefix("-") { old = (start, count) }
            if token.hasPrefix("+") { new = (start, count) }
        }

        return GitHunk(oldStart: old.start, oldCount: old.count,
                       newStart: new.start, newCount: new.count,
                       heading: heading)
    }

    /// `--- a/Sources/foo.swift` → `Sources/foo.swift`; `/dev/null` → nil.
    private static func path(from line: String) -> String? {
        var value = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
        guard value != "/dev/null" else { return nil }
        // A tab separates the path from the modification time in some diffs.
        if let tab = value.firstIndex(of: "\t") { value = String(value[value.startIndex..<tab]) }
        if value.hasPrefix("a/") || value.hasPrefix("b/") { value.removeFirst(2) }
        return value.isEmpty ? nil : value
    }
}
