import XCTest
@testable import DevClean

/// Parsing `git log` and laying out the graph. The graph is the only place in the client
/// where a mistake does not break data but lies about history, so it is checked
/// on synthetic DAGs where the answer is known in advance.
final class GitLogParserTests: XCTestCase {

    private func record(_ fields: [String]) -> String {
        fields.joined(separator: GitLog.separator)
    }

    func testParsesCommitWithMultilineBody() {
        let raw = record(["8e4f2c1", "aaa bbb", "Iván", "ivan@example.com", "1700000000",
                          "HEAD -> main, origin/main, tag: v1.0",
                          "Add café menu",
                          "Body in two lines.\n\nAnd a paragraph after the blank one, 日本語."]) + "\0"

        let commits = GitLog.parse(raw)

        XCTAssertEqual(commits.count, 1)
        let commit = commits[0]
        XCTAssertEqual(commit.oid, "8e4f2c1")
        XCTAssertEqual(commit.parents, ["aaa", "bbb"])
        XCTAssertTrue(commit.isMerge)
        XCTAssertEqual(commit.authorName, "Iván")
        XCTAssertEqual(commit.date, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(commit.subject, "Add café menu")
        XCTAssertTrue(commit.body.contains("And a paragraph after the blank one, 日本語."))
        XCTAssertEqual(commit.message.components(separatedBy: "\n").first, "Add café menu")
    }

    func testParsesRefsByKind() {
        let refs = GitRef.parse("HEAD -> main, origin/main, tag: v2, feature/login",
                                remotes: ["origin"])

        XCTAssertEqual(refs.map(\.kind), [.head, .remote, .tag, .local])
        XCTAssertEqual(refs[0].name, "main")
        XCTAssertEqual(refs[2].name, "v2")
    }

    func testRootCommitHasNoParents() {
        let raw = record(["aaa", "", "Someone", "a@b.c", "1700000000", "", "First commit", ""]) + "\0"

        let commit = GitLog.parse(raw)[0]

        XCTAssertTrue(commit.parents.isEmpty)
        XCTAssertNil(commit.base)
        XCTAssertFalse(commit.isMerge)
    }

    func testNameStatusWithRename() {
        let raw = ["M", "Sources/App.swift",
                   "R100", "docs/old name.md", "docs/new name.md",
                   "A", "new.txt"].joined(separator: "\0") + "\0"

        let files = GitLog.parseNameStatus(raw)

        XCTAssertEqual(files.count, 3)
        XCTAssertEqual(files[0].kind, .modified)
        XCTAssertEqual(files[1].kind, .renamed)
        XCTAssertEqual(files[1].originalPath, "docs/old name.md")
        XCTAssertEqual(files[1].path, "docs/new name.md")
        XCTAssertEqual(files[2].kind, .added)
    }
}

// MARK: - Graph

final class GitGraphLayoutTests: XCTestCase {

    private func commit(_ oid: String, _ parents: [String]) -> GitCommit {
        GitCommit(oid: oid, parents: parents)
    }

    func testLinearHistoryStaysInOneLane() {
        let rows = GitGraphLayout.build([
            commit("c", ["b"]), commit("b", ["a"]), commit("a", [])
        ])

        XCTAssertEqual(rows.map(\.lane), [0, 0, 0])
        XCTAssertEqual(rows[0].edges, [GitGraphEdge(from: 0, to: 0)])
        // The root commit has no line going down.
        XCTAssertTrue(rows[2].edges.isEmpty)
        XCTAssertTrue(rows[2].lanesOut.isEmpty)
    }

    /// Merge: the second parent moves to its own lane, and where the branches
    /// diverged, the lanes converge into one point again.
    func testMergeOpensSecondLaneAndClosesItAtTheFork() {
        let rows = GitGraphLayout.build([
            commit("m", ["a", "b"]),   // merge
            commit("a", ["r"]),
            commit("b", ["r"]),
            commit("r", [])
        ])

        XCTAssertEqual(rows[0].lane, 0)
        XCTAssertEqual(rows[0].edges, [GitGraphEdge(from: 0, to: 0),
                                       GitGraphEdge(from: 0, to: 1, isMerge: true)])
        XCTAssertEqual(rows[0].lanesOut, [0, 1])

        XCTAssertEqual(rows[1].lane, 0, "the first parent continues the merge's lane")
        XCTAssertEqual(rows[2].lane, 1, "the second parent lives on its own lane")

        // Both lanes were waiting for the same root — they converge in it.
        XCTAssertEqual(rows[3].lane, 0)
        XCTAssertEqual(rows[3].merging, [1])
        XCTAssertTrue(rows[3].lanesOut.isEmpty)
    }

    /// A freed lane is reused instead of growing to the right forever.
    func testFreedLaneIsReused() {
        let rows = GitGraphLayout.build([
            commit("m", ["a", "b"]),
            commit("a", ["r"]),
            commit("b", ["r"]),
            commit("r", []),
            commit("orphan", [])      // nobody's parent — takes the free lane
        ])

        XCTAssertEqual(rows[4].lane, 0)
        XCTAssertLessThanOrEqual(rows.map(\.width).max() ?? 0, 2)
    }

    func testWidthCountsAllOccupiedLanes() {
        let rows = GitGraphLayout.build([commit("m", ["a", "b"]), commit("a", ["r"])])

        XCTAssertEqual(rows[0].width, 2)
    }
}
