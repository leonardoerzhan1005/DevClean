import Foundation

/// Parses `git log` in a machine-readable format.
///
/// Fields are separated by U+001F, commits by NUL (`-z`). This is the only way
/// not to guess where a commit body ends: it can contain newlines
/// and any separator you could think of.
enum GitLog {

    static let separator = "\u{1f}"

    /// `%H %P %an %ae %at %D %s %b` — exactly what the graph and the list need.
    static let format = ["%H", "%P", "%an", "%ae", "%at", "%D", "%s", "%b"]
        .joined(separator: separator)

    static func parse(_ raw: String, remotes: [String] = []) -> [GitCommit] {
        raw.split(separator: "\0", omittingEmptySubsequences: true).compactMap { record in
            let fields = record.components(separatedBy: separator)
            guard fields.count >= 8 else { return nil }

            let oid = fields[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !oid.isEmpty else { return nil }

            return GitCommit(
                oid: oid,
                parents: fields[1].split(separator: " ").map(String.init),
                authorName: fields[2],
                authorEmail: fields[3],
                date: Date(timeIntervalSince1970: TimeInterval(fields[4]) ?? 0),
                subject: fields[6],
                body: fields[7].trimmingCharacters(in: .whitespacesAndNewlines),
                refs: GitRef.parse(fields[5], remotes: remotes))
        }
    }

    /// Parses `git diff-tree --name-status -z`: the status and the path come
    /// as separate records, and a rename has two paths.
    static func parseNameStatus(_ raw: String) -> [GitCommitFile] {
        let fields = raw.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var files: [GitCommitFile] = []
        var i = 0

        while i < fields.count {
            let code = fields[i]
            guard let letter = code.first, let kind = GitChangeKind.from(code: letter) else {
                i += 1
                continue
            }

            if kind == .renamed || kind == .copied {
                guard i + 2 < fields.count else { break }
                files.append(GitCommitFile(path: fields[i + 2],
                                           originalPath: fields[i + 1],
                                           kind: kind))
                i += 3
            } else {
                guard i + 1 < fields.count else { break }
                files.append(GitCommitFile(path: fields[i + 1], kind: kind))
                i += 2
            }
        }
        return files
    }
}

/// Lays commits out into lanes — what the graph to the left of the list is drawn from.
///
/// The algorithm is the same as in gitk and Fork: go top to bottom and keep a set
/// of "occupied" lanes, each waiting for its commit. A commit takes the lane
/// that was waiting for it (or a new one if it is nobody's parent) and hands it
/// to its first parent; the other parents get lanes of their own —
/// these are the visible merge branches.
enum GitGraphLayout {

    /// More than a dozen lanes neither fit in width nor read well;
    /// the extra ones collapse into the last lane, as in any client.
    static let maxLanes = 12

    static func build(_ commits: [GitCommit]) -> [GitGraphRow] {
        /// For each lane, the commit expected on it.
        var lanes: [String?] = []
        var rows: [GitGraphRow] = []

        func free() -> Int {
            if let index = lanes.firstIndex(where: { $0 == nil }) { return index }
            lanes.append(nil)
            return lanes.count - 1
        }

        for commit in commits {
            let occupiedBefore = lanes.indices.filter { lanes[$0] != nil }
            let waiting = lanes.indices.filter { lanes[$0] == commit.oid }

            let lane = waiting.first ?? free()
            // Several lanes were waiting for the same commit — they converge at this point.
            for extra in waiting.dropFirst() { lanes[extra] = nil }

            var row = GitGraphRow(lane: lane,
                                  lanesIn: occupiedBefore,
                                  merging: Array(waiting.dropFirst()))

            // The first parent continues the commit's lane.
            if let first = commit.parents.first {
                lanes[lane] = first
                row.edges.append(GitGraphEdge(from: lane, to: lane))
            } else {
                lanes[lane] = nil
            }

            // The other parents are merge branches.
            for parent in commit.parents.dropFirst() {
                let target = lanes.firstIndex(of: parent) ?? free()
                lanes[target] = parent
                row.edges.append(GitGraphEdge(from: lane, to: target, isMerge: true))
            }

            row.lanesOut = lanes.indices.filter { lanes[$0] != nil }
            rows.append(row)
        }

        return rows
    }
}
