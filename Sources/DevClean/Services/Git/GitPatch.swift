import Foundation

/// Builds a patch from the selected diff hunks — what partial staging
/// lives on.
///
/// Taking two hunks out of five from a finished diff and gluing them is not enough:
/// each hunk header says which line it lands on in the new
/// version of the file, and the skipped hunks shift those numbers. So the headers
/// are recalculated, and line counts are counted from the actual lines rather than taken
/// from the original patch.
enum GitPatch {

    /// - Parameters:
    ///   - file: the fully parsed diff of the file.
    ///   - hunks: indices of the hunks that go into the patch.
    ///   - reverse: the patch is prepared for applying with `--reverse`
    ///     (unstage a hunk or discard a change in the working copy).
    /// - Returns: the patch text, or `nil` if there is nothing to select.
    static func make(file: GitFileDiff, hunks selected: Set<Int>, reverse: Bool = false) -> String? {
        guard !file.isBinary, file.hunks.contains(where: { selected.contains($0.index) }) else {
            return nil
        }

        var lines = preamble(for: file)
        /// How far the line numbers have "drifted" because of the hunks left out.
        var skipped = 0

        for hunk in file.hunks {
            let oldCount = hunk.lines.filter { $0.kind == .context || $0.kind == .deletion }.count
            let newCount = hunk.lines.filter { $0.kind == .context || $0.kind == .addition }.count
            let growth = newCount - oldCount

            guard selected.contains(hunk.index) else {
                skipped += growth
                continue
            }

            var adjusted = hunk
            adjusted.oldCount = oldCount
            adjusted.newCount = newCount

            if reverse {
                // The patch lands on the "new" side of the file — it stays as is,
                // and the old side shifts by the sum of the hunks skipped above.
                adjusted.newStart = hunk.newStart
                adjusted.oldStart = max(0, hunk.oldStart + skipped)
            } else {
                // The patch lands on the "old" side: it doesn't change,
                // the new one shifts.
                adjusted.oldStart = hunk.oldStart
                adjusted.newStart = max(0, hunk.newStart - skipped)
            }

            lines.append(adjusted.header)
            lines.append(contentsOf: hunk.lines.map(\.patchLine))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    /// The file header for the patch.
    ///
    /// The preamble from `git diff` is taken verbatim — it is already correct. It is missing
    /// only in diffs without `diff --git` (for example, from `--no-index`);
    /// then we build a minimal header ourselves.
    private static func preamble(for file: GitFileDiff) -> [String] {
        let hasPaths = file.preamble.contains { $0.hasPrefix("--- ") }
            && file.preamble.contains { $0.hasPrefix("+++ ") }
        if !file.preamble.isEmpty && hasPaths { return file.preamble }

        let old = file.originalPath ?? file.path
        return ["diff --git a/\(old) b/\(file.path)",
                "--- a/\(old)",
                "+++ b/\(file.path)"]
    }
}
