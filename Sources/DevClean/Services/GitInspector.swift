import Foundation

enum GitInspector {

    private static let script = """
    p="$1"
    if [ ! -d "$p/.git" ] && ! git -C "$p" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      echo "REPO=0"; exit 0
    fi
    echo "REPO=1"
    echo "BRANCH=$(git -C "$p" branch --show-current 2>/dev/null)"
    echo "COMMITS=$(git -C "$p" rev-list --count HEAD 2>/dev/null || echo 0)"
    echo "LAST=$(git -C "$p" log -1 --format=%ct 2>/dev/null)"
    echo "DIRTY=$(git -C "$p" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    echo "REMOTE=$(git -C "$p" remote get-url origin 2>/dev/null)"
    echo "AHEAD=$(git -C "$p" rev-list --count @{u}..HEAD 2>/dev/null || echo -1)"
    echo "STASH=$(git -C "$p" stash list 2>/dev/null | wc -l | tr -d ' ')"
    """

    static func inspect(_ url: URL) -> GitInfo {
        let res = Shell.sh(script, [url.path], timeout: 25)
        var info = GitInfo()
        for line in res.out.split(separator: "\n") {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[line.startIndex..<eq])
            let value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            switch key {
            case "REPO":    info.isRepo = value == "1"
            case "BRANCH":  info.branch = value.isEmpty ? nil : value
            case "COMMITS": info.commitCount = Int(value) ?? 0
            case "LAST":    if let t = TimeInterval(value) { info.lastCommit = Date(timeIntervalSince1970: t) }
            case "DIRTY":   info.dirtyFiles = Int(value) ?? 0
            case "REMOTE":  info.remoteURL = value.isEmpty ? nil : value
            case "AHEAD":   info.ahead = Int(value) ?? -1
            case "STASH":   info.stashes = Int(value) ?? 0
            default: break
            }
        }
        return info
    }
}
