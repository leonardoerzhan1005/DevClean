import Foundation

// MARK: - File in the working copy

/// What happened to the file. The values match the porcelain v2 codes
/// but are named by meaning: nobody in the UI has to remember that `T`
/// is a file's type changing to a symlink.
enum GitChangeKind: String, Hashable, Codable {
    case added
    case modified
    case deleted
    case renamed
    case copied
    case typeChanged
    case untracked
    case conflicted

    var title: String {
        switch self {
        case .added: return "Added"
        case .modified: return "Modified"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .copied: return "Copied"
        case .typeChanged: return "Type changed"
        case .untracked: return "New"
        case .conflicted: return "Conflict"
        }
    }

    /// A one-character badge to the left of the file name — as in Tower and Fork.
    var letter: String {
        switch self {
        case .added: return "A"
        case .modified: return "M"
        case .deleted: return "D"
        case .renamed: return "R"
        case .copied: return "C"
        case .typeChanged: return "T"
        case .untracked: return "?"
        case .conflicted: return "!"
        }
    }

    static func from(code: Character) -> GitChangeKind? {
        switch code {
        case "M": return .modified
        case "A": return .added
        case "D": return .deleted
        case "R": return .renamed
        case "C": return .copied
        case "T": return .typeChanged
        case "?": return .untracked
        case "U": return .conflicted
        default: return nil
        }
    }
}

/// Where the change lives: in the index (already added to the commit) or only
/// in the working copy. The same file can be in both lists —
/// that is exactly what a partially staged file looks like.
enum GitStage: String, Hashable, Codable {
    case index
    case worktree
}

struct GitFileChange: Identifiable, Hashable, Codable {
    var path: String                // relative to the repository root
    var originalPath: String? = nil // what it was renamed from
    var kind: GitChangeKind
    var stage: GitStage
    var isSubmodule: Bool = false

    var id: String { "\(stage.rawValue):\(path)" }

    var name: String { (path as NSString).lastPathComponent }
    var directory: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir.isEmpty ? "" : dir
    }

    var isUntracked: Bool { kind == .untracked }
    var isConflicted: Bool { kind == .conflicted }

    /// A rename has no meaningful diff without the second path,
    /// and a deleted file has nothing to show from the working copy.
    var displayPath: String {
        if let originalPath, kind == .renamed || kind == .copied {
            return "\(originalPath) → \(path)"
        }
        return path
    }
}

// MARK: - Working copy state

struct GitWorkingCopy: Hashable, Codable {
    var branch: String? = nil           // nil = detached HEAD
    var headOID: String? = nil          // nil = no commits yet
    var upstream: String? = nil
    var ahead: Int = 0
    var behind: Int = 0

    var staged: [GitFileChange] = []
    var unstaged: [GitFileChange] = []
    var conflicted: [GitFileChange] = []

    /// A merge or rebase is in progress — a normal commit is not possible.
    var operationInProgress: GitOperation? = nil

    var isEmptyRepo: Bool { headOID == nil }
    var hasUpstream: Bool { upstream != nil }
    var isClean: Bool { staged.isEmpty && unstaged.isEmpty && conflicted.isEmpty }
    var canCommit: Bool { !staged.isEmpty && conflicted.isEmpty && operationInProgress == nil }

    var branchTitle: String { branch ?? "detached HEAD" }
}

/// An unfinished operation in the repository: while it is pending, a normal commit
/// is either forbidden or means something quite different from what the user expects.
enum GitOperation: String, Hashable, Codable {
    case merge
    case rebase
    case cherryPick
    case revert
    case bisect

    var title: String {
        switch self {
        case .merge: return "Merge in progress"
        case .rebase: return "Rebase in progress"
        case .cherryPick: return "Cherry-pick in progress"
        case .revert: return "Revert in progress"
        case .bisect: return "Bisect in progress"
        }
    }

    var hint: String {
        switch self {
        case .merge: return "Resolve the conflicts and finish the merge in the terminal: git merge --continue or git merge --abort."
        case .rebase: return "Continue or abort in the terminal: git rebase --continue / --abort."
        case .cherryPick: return "Finish in the terminal: git cherry-pick --continue / --abort."
        case .revert: return "Finish in the terminal: git revert --continue / --abort."
        case .bisect: return "Finish the search in the terminal: git bisect reset."
        }
    }
}

// MARK: - Diff

enum GitDiffLineKind: String, Hashable, Codable {
    case context
    case addition
    case deletion
    /// "\ No newline at end of file" is part of the patch but not a line of the file.
    case noNewline
}

struct GitDiffLine: Identifiable, Hashable, Codable {
    var kind: GitDiffLineKind
    var text: String            // without the leading +/-/space
    var oldLine: Int? = nil
    var newLine: Int? = nil
    var index: Int = 0          // sequence number within the file's diff

    var id: Int { index }

    /// The line as it appears in the patch.
    var patchLine: String {
        switch kind {
        case .context: return " " + text
        case .addition: return "+" + text
        case .deletion: return "-" + text
        case .noNewline: return "\\ No newline at end of file"
        }
    }
}

struct GitHunk: Identifiable, Hashable, Codable {
    var oldStart: Int
    var oldCount: Int
    var newStart: Int
    var newCount: Int
    /// The text after the second `@@` — usually the function name.
    var heading: String = ""
    var lines: [GitDiffLine] = []
    var index: Int = 0

    var id: Int { index }

    var header: String {
        let old = oldCount == 1 ? "\(oldStart)" : "\(oldStart),\(oldCount)"
        let new = newCount == 1 ? "\(newStart)" : "\(newStart),\(newCount)"
        let tail = heading.isEmpty ? "" : " \(heading)"
        return "@@ -\(old) +\(new) @@\(tail)"
    }

    var additions: Int { lines.filter { $0.kind == .addition }.count }
    var deletions: Int { lines.filter { $0.kind == .deletion }.count }
}

struct GitFileDiff: Hashable, Codable {
    var path: String
    var originalPath: String? = nil
    /// The lines before the first `@@`: `diff --git`, `index`, `---`, `+++`, modes.
    /// Kept verbatim — the patch for partial staging is built from them.
    var preamble: [String] = []
    var hunks: [GitHunk] = []
    var isBinary: Bool = false
    /// The file is in neither revision — there is nothing to diff against.
    var isEmpty: Bool { hunks.isEmpty && !isBinary }

    /// This is not a file but a nested repository with unsaved changes inside.
    /// Git shows it as the line "Subproject commit …-dirty"; it cannot be added to the commit
    /// until the changes are committed inside the nested repository itself.
    var isDirtySubmodule: Bool {
        hunks.contains { hunk in
            hunk.lines.contains { $0.text.hasPrefix("Subproject commit ") && $0.text.hasSuffix("-dirty") }
        }
    }

    var additions: Int { hunks.reduce(0) { $0 + $1.additions } }
    var deletions: Int { hunks.reduce(0) { $0 + $1.deletions } }
}
