import XCTest
@testable import DevClean

/// Parsing git's machine output. A mistake is expensive here: a misread
/// status means the wrong file staged, and a wrongly built patch means "corrupt
/// patch" at best and a lost edit at worst.
final class GitStatusParserTests: XCTestCase {

    /// Porcelain v2 records are separated by NUL; for a rename the old path comes
    /// as a separate record right after.
    private func porcelain(_ entries: [String]) -> String {
        entries.joined(separator: "\0") + "\0"
    }

    func testReadsBranchAndTracking() {
        let raw = porcelain([
            "# branch.oid 8e4f2c1d",
            "# branch.head feature/login",
            "# branch.upstream origin/feature/login",
            "# branch.ab +3 -2"
        ])

        let copy = GitStatusParser.parse(raw)

        XCTAssertEqual(copy.branch, "feature/login")
        XCTAssertEqual(copy.upstream, "origin/feature/login")
        XCTAssertEqual(copy.ahead, 3)
        XCTAssertEqual(copy.behind, 2)
        XCTAssertEqual(copy.headOID, "8e4f2c1d")
        XCTAssertFalse(copy.isEmptyRepo)
    }

    func testEmptyRepositoryHasNoHead() {
        let copy = GitStatusParser.parse(porcelain(["# branch.oid (initial)", "# branch.head main"]))

        XCTAssertTrue(copy.isEmptyRepo)
        XCTAssertEqual(copy.branch, "main")
        XCTAssertNil(copy.upstream)
    }

    func testDetachedHeadHasNoBranch() {
        let copy = GitStatusParser.parse(porcelain(["# branch.oid abc", "# branch.head (detached)"]))

        XCTAssertNil(copy.branch)
        XCTAssertEqual(copy.branchTitle, "detached HEAD")
    }

    func testSplitsIndexAndWorktree() {
        let raw = porcelain([
            "1 M. N... 100644 100644 100644 aaa bbb README.md",
            "1 .M N... 100644 100644 100644 ccc ddd Sources/App.swift",
            "1 MM N... 100644 100644 100644 eee fff Package.swift"
        ])

        let copy = GitStatusParser.parse(raw)

        XCTAssertEqual(copy.staged.map(\.path), ["Package.swift", "README.md"])
        XCTAssertEqual(copy.unstaged.map(\.path), ["Package.swift", "Sources/App.swift"])
        // A partially staged file shows up in both lists — and it is not a duplicate
        // but two different changes to one file.
        XCTAssertEqual(copy.staged.first { $0.path == "Package.swift" }?.kind, .modified)
        XCTAssertEqual(copy.unstaged.first { $0.path == "Package.swift" }?.kind, .modified)
    }

    func testRenameKeepsOriginalPath() {
        let raw = porcelain([
            "2 R. N... 100644 100644 100644 aaa bbb R100 Sources/New Name.swift",
            "Sources/Old Name.swift"
        ])

        let copy = GitStatusParser.parse(raw)

        XCTAssertEqual(copy.staged.count, 1)
        let file = try! XCTUnwrap(copy.staged.first)
        XCTAssertEqual(file.kind, .renamed)
        XCTAssertEqual(file.path, "Sources/New Name.swift")
        XCTAssertEqual(file.originalPath, "Sources/Old Name.swift")
        XCTAssertEqual(file.displayPath, "Sources/Old Name.swift → Sources/New Name.swift")
    }

    func testUntrackedWithSpacesAndDeletion() {
        let raw = porcelain([
            "? naïve café notes.txt",
            "1 .D N... 100644 100644 000000 aaa bbb docs/old.md"
        ])

        let copy = GitStatusParser.parse(raw)

        XCTAssertEqual(copy.unstaged.first { $0.isUntracked }?.path, "naïve café notes.txt")
        XCTAssertEqual(copy.unstaged.first { $0.path == "docs/old.md" }?.kind, .deleted)
    }

    func testConflictsGoToTheirOwnList() {
        let raw = porcelain([
            "u UU N... 100644 100644 100644 100644 aaa bbb ccc Sources/Merge.swift"
        ])

        let copy = GitStatusParser.parse(raw)

        XCTAssertEqual(copy.conflicted.map(\.path), ["Sources/Merge.swift"])
        XCTAssertTrue(copy.staged.isEmpty)
        XCTAssertFalse(copy.canCommit)
    }
}

// MARK: - Diff

final class GitDiffParserTests: XCTestCase {

    private let sample = """
    diff --git a/a.txt b/a.txt
    index 1111111..2222222 100644
    --- a/a.txt
    +++ b/a.txt
    @@ -1,3 +1,4 @@ func header()
     one
    +inserted
     two
     three
    @@ -10,3 +11,3 @@
     ten
    -eleven
    +ELEVEN
     twelve
    """

    func testParsesHunksAndLineNumbers() {
        let files = GitDiffParser.parse(sample + "\n")

        XCTAssertEqual(files.count, 1)
        let file = files[0]
        XCTAssertEqual(file.path, "a.txt")
        XCTAssertEqual(file.hunks.count, 2)
        XCTAssertEqual(file.additions, 2)
        XCTAssertEqual(file.deletions, 1)

        let first = file.hunks[0]
        XCTAssertEqual(first.heading, "func header()")
        XCTAssertEqual(first.oldStart, 1)
        XCTAssertEqual(first.newCount, 4)
        XCTAssertEqual(first.lines.map(\.kind), [.context, .addition, .context, .context])
        // An added line exists only in the new version of the file.
        XCTAssertNil(first.lines[1].oldLine)
        XCTAssertEqual(first.lines[1].newLine, 2)
        XCTAssertEqual(first.lines[2].oldLine, 2)
        XCTAssertEqual(first.lines[2].newLine, 3)

        XCTAssertEqual(file.hunks[1].oldStart, 10)
        XCTAssertEqual(file.hunks[1].newStart, 11)
    }

    func testKeepsPreambleForPatchBuilding() {
        let file = GitDiffParser.parse(sample + "\n")[0]

        XCTAssertEqual(file.preamble.first, "diff --git a/a.txt b/a.txt")
        XCTAssertTrue(file.preamble.contains("--- a/a.txt"))
        XCTAssertTrue(file.preamble.contains("+++ b/a.txt"))
    }

    func testNoNewlineMarkerIsNotAFileLine() {
        let raw = """
        diff --git a/a.txt b/a.txt
        --- a/a.txt
        +++ b/a.txt
        @@ -1,1 +1,1 @@
        -old
        +new
        \\ No newline at end of file
        """

        let file = GitDiffParser.parse(raw + "\n")[0]

        XCTAssertEqual(file.hunks[0].lines.last?.kind, .noNewline)
        XCTAssertEqual(file.additions, 1)
        XCTAssertEqual(file.deletions, 1)
    }

    func testBinaryFileIsMarked() {
        let raw = """
        diff --git a/logo.png b/logo.png
        index 1111111..2222222 100644
        Binary files a/logo.png and b/logo.png differ
        """

        let file = GitDiffParser.parse(raw + "\n")[0]

        XCTAssertTrue(file.isBinary)
        XCTAssertTrue(file.hunks.isEmpty)
    }

    func testNewFileTakesPathFromPlusSide() {
        let raw = """
        diff --git a/new.txt b/new.txt
        new file mode 100644
        index 0000000..1111111
        --- /dev/null
        +++ b/new.txt
        @@ -0,0 +1,2 @@
        +first
        +second
        """

        let file = GitDiffParser.parse(raw + "\n")[0]

        XCTAssertEqual(file.path, "new.txt")
        XCTAssertNil(file.originalPath)
        XCTAssertEqual(file.hunks[0].oldCount, 0)
        XCTAssertEqual(file.additions, 2)
    }
}

// MARK: - Building the patch

final class GitPatchTests: XCTestCase {

    private func diff() -> GitFileDiff {
        GitDiffParser.parse("""
        diff --git a/a.txt b/a.txt
        index 1111111..2222222 100644
        --- a/a.txt
        +++ b/a.txt
        @@ -1,3 +1,4 @@
         one
        +inserted
         two
         three
        @@ -10,3 +11,3 @@
         ten
        -eleven
        +ELEVEN
         twelve

        """)[0]
    }

    func testSingleHunkPatchKeepsHeaderAndBody() {
        let patch = try! XCTUnwrap(GitPatch.make(file: diff(), hunks: [0]))

        XCTAssertTrue(patch.hasPrefix("diff --git a/a.txt b/a.txt\n"))
        XCTAssertTrue(patch.contains("@@ -1,3 +1,4 @@"))
        XCTAssertTrue(patch.contains("\n+inserted\n"))
        // The second hunk did not go into the patch.
        XCTAssertFalse(patch.contains("ELEVEN"))
        XCTAssertTrue(patch.hasSuffix("\n"))
    }

    /// A skipped hunk shifts the numbering: if the header is not recalculated,
    /// git will put the edit three lines lower than it should.
    func testSkippedHunkShiftsNewSideStart() {
        let patch = try! XCTUnwrap(GitPatch.make(file: diff(), hunks: [1]))

        XCTAssertTrue(patch.contains("@@ -10,3 +10,3 @@"),
                      "expected the new side shifted by the skipped insertion, got:\n\(patch)")
    }

    /// A reverse patch applies to the new side of the file — the old side is the one to shift.
    func testReversePatchShiftsOldSideStart() {
        let patch = try! XCTUnwrap(GitPatch.make(file: diff(), hunks: [1], reverse: true))

        XCTAssertTrue(patch.contains("@@ -11,3 +11,3 @@"),
                      "expected the old side shifted, got:\n\(patch)")
    }

    func testNothingSelectedGivesNoPatch() {
        XCTAssertNil(GitPatch.make(file: diff(), hunks: []))
    }

    func testBinaryFileCannotBeStagedByHunks() {
        var file = diff()
        file.isBinary = true
        XCTAssertNil(GitPatch.make(file: file, hunks: [0]))
    }
}

// MARK: - Secrets and hints

final class GitSecretsTests: XCTestCase {

    func testFindsKeysAndEnvironments() {
        let found = GitSecrets.suspicious([
            "src/index.js", ".env", "config/.env.production", "keys/server.pem",
            ".env.example", "README.md", "certs/app.mobileprovision"
        ])

        XCTAssertEqual(found, [".env", "config/.env.production", "keys/server.pem",
                               "certs/app.mobileprovision"])
    }

    func testExplainsTypicalFailures() {
        XCTAssertNotNil(GitErrorHint.explain("fatal: could not read Username for 'https://github.com'"))
        XCTAssertNotNil(GitErrorHint.explain("git@github.com: Permission denied (publickey)."))
        XCTAssertNotNil(GitErrorHint.explain("! [rejected] main -> main (non-fast-forward)"))
        XCTAssertNil(GitErrorHint.explain("Everything up-to-date"))
    }
}
