import Foundation

// MARK: - Commit

struct GitCommit: Identifiable, Hashable, Codable {
    var oid: String
    var parents: [String] = []
    var authorName: String = ""
    var authorEmail: String = ""
    var date: Date = .distantPast
    var subject: String = ""
    var body: String = ""
    /// Branches and tags pointing at this commit, already parsed.
    var refs: [GitRef] = []

    var id: String { oid }

    var shortOID: String { String(oid.prefix(7)) }
    var isMerge: Bool { parents.count > 1 }
    /// The first parent is what the commit "landed on". A root commit has none.
    var base: String? { parents.first }

    var message: String {
        body.isEmpty ? subject : subject + "\n\n" + body
    }
}

/// A ref pointing at a commit. The kind is needed for color and order:
/// HEAD and the local branch matter more than a dozen remote refs.
struct GitRef: Hashable, Codable, Identifiable {
    enum Kind: String, Hashable, Codable {
        case head          // HEAD -> main
        case local
        case remote
        case tag
    }

    var name: String
    var kind: Kind

    var id: String { "\(kind.rawValue):\(name)" }

    /// `%D` gives the refs as one string: "HEAD -> main, origin/main, tag: v1.0".
    ///
    /// `origin/main` cannot be told from a local `feature/login` by the slash —
    /// that takes the list of remotes, so it comes from outside.
    static func parse(_ raw: String, remotes: [String] = []) -> [GitRef] {
        raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { entry in
                if entry.hasPrefix("HEAD -> ") {
                    return GitRef(name: String(entry.dropFirst("HEAD -> ".count)), kind: .head)
                }
                if entry == "HEAD" { return GitRef(name: "HEAD", kind: .head) }
                if entry.hasPrefix("tag: ") {
                    return GitRef(name: String(entry.dropFirst("tag: ".count)), kind: .tag)
                }
                if remotes.contains(where: { entry.hasPrefix($0 + "/") }) {
                    return GitRef(name: entry, kind: .remote)
                }
                return GitRef(name: entry, kind: .local)
            }
    }
}

// MARK: - Graph lanes

/// A graph edge within one row: from the commit's lane to the parent's lane.
struct GitGraphEdge: Hashable, Codable {
    var from: Int
    var to: Int
    /// An edge to the second and later parents — a merge line.
    var isMerge: Bool = false
}

/// A graph row: where the dot sits, which lanes pass by
/// and where the lines to the parents go.
struct GitGraphRow: Hashable, Codable {
    var lane: Int = 0
    /// Lanes occupied above the row (coming from the top).
    var lanesIn: [Int] = []
    /// Lanes occupied below the row (going down).
    var lanesOut: [Int] = []
    /// Lanes that converge into this commit from above, except its own.
    var merging: [Int] = []
    var edges: [GitGraphEdge] = []

    var width: Int {
        1 + max(lane, max(lanesIn.max() ?? 0, lanesOut.max() ?? 0))
    }
}

// MARK: - File in a commit

struct GitCommitFile: Identifiable, Hashable, Codable {
    var path: String
    var originalPath: String? = nil
    var kind: GitChangeKind

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var directory: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir.isEmpty ? "" : dir
    }

    var displayPath: String {
        if let originalPath, kind == .renamed || kind == .copied {
            return "\(originalPath) → \(path)"
        }
        return path
    }
}

// MARK: - Branches

struct GitBranch: Identifiable, Hashable, Codable {
    var name: String            // main, origin/main
    var isRemote: Bool
    var isCurrent: Bool = false
    var upstream: String? = nil
    var ahead: Int = 0
    var behind: Int = 0
    var lastCommit: Date? = nil
    var subject: String = ""

    var id: String { (isRemote ? "remote:" : "local:") + name }

    /// "origin/feature/login" → "feature/login".
    var shortName: String {
        guard isRemote, let slash = name.firstIndex(of: "/") else { return name }
        return String(name[name.index(after: slash)...])
    }

    var trackingSummary: String? {
        guard ahead > 0 || behind > 0 else { return nil }
        var parts: [String] = []
        if ahead > 0 { parts.append("↑\(ahead)") }
        if behind > 0 { parts.append("↓\(behind)") }
        return parts.joined(separator: " ")
    }
}

struct GitStashEntry: Identifiable, Hashable, Codable {
    var index: Int              // stash@{0}
    var message: String
    var date: Date? = nil

    var id: Int { index }
    var name: String { "stash@{\(index)}" }
}
