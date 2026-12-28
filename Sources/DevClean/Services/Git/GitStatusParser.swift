import Foundation

/// Parses `git status --porcelain=v2 --branch -z`.
///
/// The v2 format, not the familiar v1, is a deliberate choice: only it gives the branch,
/// the upstream and the ahead/behind counters in one call and explicitly marks
/// renames with a second path. The `-z` switch removes the escaping question:
/// file names with spaces, quotes and Cyrillic arrive as is.
enum GitStatusParser {

    static func parse(_ raw: String) -> GitWorkingCopy {
        var copy = GitWorkingCopy()

        // Records are separated by NUL; a rename's path and original path are
        // two adjacent records, so we walk by index rather than for-in.
        let fields = raw.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        var i = 0

        while i < fields.count {
            let entry = fields[i]
            i += 1
            guard !entry.isEmpty else { continue }

            switch entry.first {
            case "#":
                applyHeader(entry, to: &copy)

            case "1":
                if let change = ordinary(entry) { add(change, to: &copy) }

            case "2":
                // A rename record is followed by the old path as a separate field.
                let original = i < fields.count ? fields[i] : nil
                if original != nil { i += 1 }
                if let change = renamed(entry, original: original) { add(change, to: &copy) }

            case "u":
                if let path = lastField(entry, after: 10) {
                    copy.conflicted.append(GitFileChange(path: path, kind: .conflicted, stage: .worktree))
                }

            case "?":
                let path = String(entry.dropFirst(2))
                if !path.isEmpty {
                    copy.unstaged.append(GitFileChange(path: path, kind: .untracked, stage: .worktree))
                }

            default:
                // `!` — ignored files; we don't request them.
                break
            }
        }

        copy.staged.sort { $0.path < $1.path }
        copy.unstaged.sort { $0.path < $1.path }
        copy.conflicted.sort { $0.path < $1.path }
        return copy
    }

    // MARK: Headers

    private static func applyHeader(_ entry: String, to copy: inout GitWorkingCopy) {
        let parts = entry.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 3 else { return }
        let value = parts[2]

        switch parts[1] {
        case "branch.oid":
            copy.headOID = value == "(initial)" ? nil : value
        case "branch.head":
            copy.branch = value == "(detached)" ? nil : value
        case "branch.upstream":
            copy.upstream = value.isEmpty ? nil : value
        case "branch.ab":
            // "+3 -1"
            for token in value.split(separator: " ") {
                let number = Int(token.dropFirst()) ?? 0
                if token.hasPrefix("+") { copy.ahead = number }
                if token.hasPrefix("-") { copy.behind = number }
            }
        default:
            break
        }
    }

    // MARK: Records

    /// `1 XY sub mH mI mW hH hI path`
    private static func ordinary(_ entry: String) -> [GitFileChange]? {
        let parts = entry.split(separator: " ", maxSplits: 8).map(String.init)
        guard parts.count == 9 else { return nil }
        return changes(codes: parts[1], submodule: parts[2], path: parts[8], original: nil)
    }

    /// `2 XY sub mH mI mW hH hI Xscore path` + the old path as a separate record.
    private static func renamed(_ entry: String, original: String?) -> [GitFileChange]? {
        let parts = entry.split(separator: " ", maxSplits: 9).map(String.init)
        guard parts.count == 10 else { return nil }
        return changes(codes: parts[1], submodule: parts[2], path: parts[9], original: original)
    }

    private static func changes(codes: String, submodule: String,
                                path: String, original: String?) -> [GitFileChange]? {
        guard codes.count == 2, !path.isEmpty else { return nil }
        let index = codes[codes.startIndex]
        let worktree = codes[codes.index(after: codes.startIndex)]
        let isSubmodule = submodule.first == "S"

        var result: [GitFileChange] = []
        if index != ".", let kind = GitChangeKind.from(code: index) {
            result.append(GitFileChange(path: path, originalPath: original,
                                        kind: kind, stage: .index, isSubmodule: isSubmodule))
        }
        if worktree != ".", let kind = GitChangeKind.from(code: worktree) {
            // There are no renames in the working copy: there the file is simply
            // modified relative to what is already in the index.
            let resolved: GitChangeKind = (kind == .renamed || kind == .copied) ? .modified : kind
            result.append(GitFileChange(path: path, originalPath: original,
                                        kind: resolved, stage: .worktree, isSubmodule: isSubmodule))
        }
        return result.isEmpty ? nil : result
    }

    private static func add(_ changes: [GitFileChange], to copy: inout GitWorkingCopy) {
        for change in changes {
            switch change.stage {
            case .index: copy.staged.append(change)
            case .worktree: copy.unstaged.append(change)
            }
        }
    }

    /// The path in a `u` record — everything left after `count` service fields.
    private static func lastField(_ entry: String, after count: Int) -> String? {
        let parts = entry.split(separator: " ", maxSplits: count).map(String.init)
        guard parts.count == count + 1, !parts[count].isEmpty else { return nil }
        return parts[count]
    }
}
