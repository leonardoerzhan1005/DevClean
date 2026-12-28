import XCTest
@testable import DevClean

/// Splitting project weight into layers: rules by name and a check on real files.
final class LayerRulesTests: XCTestCase {

    func testFilesAreSortedByNameAndExtension() {
        let expected: [String: ProjectLayer] = [
            "main.swift": .source, "App.TSX": .source, "Makefile": .source, ".gitignore": .source,
            ".env.local": .source, "Cargo.lock": .source,
            "hero.png": .assets, "Level.umap": .assets, "model.safetensors": .assets,
            "release.zip": .artifacts, "libfoo.a": .artifacts, "app.apk": .artifacts,
            "debug.log": .environment, ".DS_Store": .environment,
            "cache.udd": .unknown, "binaryblob": .unknown
        ]
        for (name, layer) in expected {
            XCTAssertEqual(LayerRules.layer(forFile: name), layer, name)
        }
    }

    func testFoldersThatDecideForTheirContents() {
        XCTAssertEqual(LayerRules.layer(forDirectory: ".idea"), .environment)
        XCTAssertEqual(LayerRules.layer(forDirectory: "xcuserdata"), .environment)
        XCTAssertEqual(LayerRules.layer(forDirectory: "Game.xcarchive"), .artifacts)
        XCTAssertEqual(LayerRules.layer(forDirectory: "Assets.xcassets"), .assets)
        XCTAssertNil(LayerRules.layer(forDirectory: "Sources"))
        XCTAssertNil(LayerRules.layer(forDirectory: ".github"))
    }

    func testDownloadedFoldersAreDependenciesAndTheRestIsBuild() {
        XCTAssertEqual(JunkRules.match(dirName: "node_modules", markers: [])?.layer, .dependencies)
        XCTAssertEqual(JunkRules.match(dirName: ".venv", markers: [])?.layer, .dependencies)
        XCTAssertEqual(JunkRules.match(dirName: "target", markers: ["Cargo.toml"])?.layer, .build)
        XCTAssertEqual(JunkRules.match(dirName: "Library", markers: ["ProjectSettings"])?.layer, .build)
    }

    func testUnknownIsWhatNoLayerClaimed() {
        var project = DevProject(url: URL(fileURLWithPath: "/tmp/demo"), name: "demo")
        project.totalSize = 1000
        project.junk = [JunkEntry(path: URL(fileURLWithPath: "/tmp/demo/node_modules"),
                                  ruleName: "node_modules", ecosystem: .node, confidence: .high,
                                  restoreHint: "npm install", size: 400, layer: .dependencies)]
        project.measuredLayers = [.source: 250, .assets: 150]
        XCTAssertEqual(project.size(of: .dependencies), 400)
        XCTAssertEqual(project.size(of: .build), 0)
        XCTAssertEqual(project.size(of: .unknown), 200)
        XCTAssertEqual(ProjectLayer.allCases.reduce(0) { $0 + project.size(of: $1) }, project.totalSize)

        // After cleaning, the layer goes away together with the junk record.
        project.junk = []
        project.totalSize = 600
        XCTAssertEqual(project.size(of: .dependencies), 0)
        XCTAssertEqual(project.size(of: .unknown), 200)
    }
}

final class LayerScanTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("devclean-layers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeFile(_ path: String, bytes: Int) {
        let url = root.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data(repeating: 0x41, count: bytes))
    }

    private func scan() -> [DevProject] {
        ProjectScanner.scan(roots: [root], maxDepth: 4, excludedNames: []) { _ in }
    }

    /// Sizes on disk are rounded to blocks, so we compare with a margin.
    private func assertSize(_ project: DevProject, _ layer: ProjectLayer, about bytes: Int64,
                            file: StaticString = #filePath, line: UInt = #line) {
        let size = project.size(of: layer)
        XCTAssertTrue((bytes..<bytes + 16_384).contains(size),
                      "\(layer.title): \(size), expected about \(bytes)", file: file, line: line)
    }

    func testEveryByteLandsInOneLayer() throws {
        makeFile("game/package.json", bytes: 100)
        makeFile("game/src/main.ts", bytes: 10_000)
        makeFile("game/art/hero.png", bytes: 50_000)
        makeFile("game/release/game.zip", bytes: 30_000)
        makeFile("game/.idea/workspace.xml", bytes: 20_000)
        makeFile("game/data/level.xyz", bytes: 40_000)
        makeFile("game/node_modules/dep/index.js", bytes: 60_000)
        makeFile("game/.next/cache.bin", bytes: 70_000)
        makeFile("game/.git/objects/pack.bin", bytes: 80_000)

        let game = try XCTUnwrap(scan().first { $0.name == "game" })

        assertSize(game, .source, about: 10_000)
        assertSize(game, .assets, about: 50_000)
        assertSize(game, .artifacts, about: 30_000)
        assertSize(game, .environment, about: 20_000)
        assertSize(game, .unknown, about: 40_000)
        assertSize(game, .dependencies, about: 60_000)
        assertSize(game, .build, about: 70_000)
        assertSize(game, .history, about: 80_000)
        XCTAssertEqual(ProjectLayer.allCases.reduce(0) { $0 + game.size(of: $1) }, game.totalSize,
                       "Layers must add up to the project weight")
        XCTAssertEqual(game.size(of: .build) + game.size(of: .dependencies), game.junkSize)
        XCTAssertEqual(game.topUnknown.first?.name, "data")
    }

    /// `vendor` without composer.json is not junk, but the scanner does not know
    /// what it is either: the weight must land in "unrecognized" under the folder name.
    func testAmbiguousFolderStaysUnrecognized() throws {
        makeFile("tool/Cargo.toml", bytes: 100)
        makeFile("tool/src/main.rs", bytes: 5_000)
        makeFile("tool/vendor/lib/huge.rs", bytes: 300_000)

        let tool = try XCTUnwrap(scan().first { $0.name == "tool" })
        assertSize(tool, .unknown, about: 300_000)
        XCTAssertEqual(tool.topUnknown.first?.name, "vendor")
        XCTAssertEqual(tool.unknownByTop["vendor"], tool.size(of: .unknown))
    }

    func testNestedRepositoryCountsAsHistory() throws {
        makeFile("mono/package.json", bytes: 100)
        makeFile("mono/.git/objects/a.bin", bytes: 20_000)
        makeFile("mono/libs/sub/.git/objects/b.bin", bytes: 40_000)
        makeFile("mono/libs/sub/index.js", bytes: 1_000)

        let mono = try XCTUnwrap(scan().first { $0.name == "mono" })
        assertSize(mono, .history, about: 60_000)
        XCTAssertEqual(mono.size(of: .unknown), 0)
    }

    func testEditorFoldersInsideXcodeProjectAreEnvironment() throws {
        makeFile("ios/App.xcodeproj/project.pbxproj", bytes: 8_000)
        makeFile("ios/App.xcodeproj/xcuserdata/me.xcuserdatad/state.bin", bytes: 24_000)
        makeFile("ios/App/Assets.xcassets/icon.imageset/Contents.json", bytes: 4_000)

        let ios = try XCTUnwrap(scan().first { $0.name == "ios" })
        assertSize(ios, .source, about: 8_000)
        assertSize(ios, .environment, about: 24_000)
        assertSize(ios, .assets, about: 4_000)
    }
}
