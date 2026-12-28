import XCTest
import CoreGraphics
@testable import DevClean

final class BigFilesParsingTests: XCTestCase {

    func testParsesStatOutput() throws {
        let file = try XCTUnwrap(BigFilesService.parse("1150695523|1787255454|/Users/me/dump.sql"))
        XCTAssertEqual(file.size, 1_150_695_523)
        XCTAssertEqual(file.url.path, "/Users/me/dump.sql")
        XCTAssertEqual(file.modified.timeIntervalSince1970, 1_787_255_454, accuracy: 1)
    }

    func testPathWithSeparatorSurvives() throws {
        // "|" in a file name is rare, but parsing must not break on it.
        let file = try XCTUnwrap(BigFilesService.parse("100|1700000000|/Users/me/we|rd name.zip"))
        XCTAssertEqual(file.url.lastPathComponent, "we|rd name.zip")
        XCTAssertEqual(file.size, 100)
    }

    func testGarbageIsRejected() {
        XCTAssertNil(BigFilesService.parse(""))
        XCTAssertNil(BigFilesService.parse("not a number|1700000000|/a"))
        XCTAssertNil(BigFilesService.parse("100|1700000000"))
        XCTAssertNil(BigFilesService.parse("0|1700000000|/a"), "Zero-size files are of no interest")
    }

    func testCategoryByExtension() {
        XCTAssertEqual(DiskCategory.forFile("dump.sql"), .database)
        XCTAssertEqual(DiskCategory.forFile("Installer.dmg"), .diskImage)
        XCTAssertEqual(DiskCategory.forFile("clip.MP4"), .media)
        XCTAssertEqual(DiskCategory.forFile("bundle.tar.gz"), .archive)
        XCTAssertEqual(DiskCategory.forFile("main.swift"), .code)
        XCTAssertEqual(DiskCategory.forFile("notes"), .other)
    }

    func testCategoryForDirectory() {
        XCTAssertEqual(DiskCategory.forDirectory("node_modules"), .junk)
        XCTAssertEqual(DiskCategory.forDirectory(".config"), .system)
        XCTAssertEqual(DiskCategory.forDirectory("Projects"), .folder)
    }

    /// The home Library is not a Unity project; it must not be colored as junk.
    func testAmbiguousDirectoriesNeedMarkers() {
        XCTAssertEqual(DiskCategory.forDirectory("Library"), .system)
        XCTAssertEqual(DiskCategory.forDirectory("Library", markers: ["ProjectSettings"]), .junk)
        XCTAssertEqual(DiskCategory.forDirectory("target"), .folder)
        XCTAssertEqual(DiskCategory.forDirectory("target", markers: ["Cargo.toml"]), .junk)
        XCTAssertEqual(DiskCategory.forDirectory("build"), .folder)
        XCTAssertEqual(DiskCategory.forDirectory("build", markers: ["build.gradle"]), .junk)
    }
}

final class BundleIdentifierTests: XCTestCase {

    func testRecognisesReverseDNS() {
        XCTAssertTrue(AppsService.isBundleIdentifier("com.company.app"))
        XCTAssertTrue(AppsService.isBundleIdentifier("org.mozilla.firefox.helper"))
        XCTAssertTrue(AppsService.isBundleIdentifier("com.jetbrains.cwm.guest-EAP"))
    }

    func testRejectsOrdinaryFolderNames() {
        // Otherwise half of ~/Library/Caches ends up in "leftovers of removed apps".
        XCTAssertFalse(AppsService.isBundleIdentifier("Blender"))
        XCTAssertFalse(AppsService.isBundleIdentifier("Animoji"))
        XCTAssertFalse(AppsService.isBundleIdentifier("Cleanup At Startup"))
        XCTAssertFalse(AppsService.isBundleIdentifier("com.company"))
        XCTAssertFalse(AppsService.isBundleIdentifier(".hidden.file.here"))
        XCTAssertFalse(AppsService.isBundleIdentifier("a.b.c."))
    }
}

final class TreemapTests: XCTestCase {

    private let bounds = CGRect(x: 0, y: 0, width: 400, height: 250)

    func testTilesCoverAreaProportionally() {
        let values: [Int64] = [1000, 500, 250, 250]
        let tiles = Treemap.layout(values, value: { $0 }, in: bounds)
        XCTAssertEqual(tiles.count, values.count)

        let totalArea = tiles.reduce(0.0) { $0 + Double($1.rect.width * $1.rect.height) }
        XCTAssertEqual(totalArea, Double(bounds.width * bounds.height), accuracy: 1)

        // The area of each tile is proportional to its value
        let unit = Double(bounds.width * bounds.height) / 2000.0
        for tile in tiles {
            let expected = Double(tile.item) * unit
            XCTAssertEqual(Double(tile.rect.width * tile.rect.height), expected, accuracy: 1)
        }
    }

    func testTilesStayInsideBounds() {
        let tiles = Treemap.layout(Array<Int64>(1...40), value: { $0 }, in: bounds)
        for tile in tiles {
            XCTAssertGreaterThanOrEqual(tile.rect.minX, -0.001)
            XCTAssertGreaterThanOrEqual(tile.rect.minY, -0.001)
            XCTAssertLessThanOrEqual(tile.rect.maxX, bounds.maxX + 0.001)
            XCTAssertLessThanOrEqual(tile.rect.maxY, bounds.maxY + 0.001)
        }
    }

    func testTilesDoNotOverlap() {
        let tiles = Treemap.layout([Int64](repeating: 100, count: 9), value: { $0 }, in: bounds)
        for (index, tile) in tiles.enumerated() {
            for other in tiles[(index + 1)...] {
                let intersection = tile.rect.intersection(other.rect)
                XCTAssertTrue(intersection.isNull || intersection.width < 0.01 || intersection.height < 0.01,
                              "Tiles overlap")
            }
        }
    }

    func testDegenerateInputIsSafe() {
        XCTAssertTrue(Treemap.layout([Int64](), value: { $0 }, in: bounds).isEmpty)
        XCTAssertTrue(Treemap.layout([0, 0], value: { $0 }, in: bounds).isEmpty)
        XCTAssertTrue(Treemap.layout([100], value: { $0 }, in: .zero).isEmpty)
    }

    func testSquarifiedBeatsNaiveStripes() {
        // The point of the algorithm is tiles close to a square. We check that
        // none has degenerated into a strip with a ratio worse than 1:12.
        let tiles = Treemap.layout([Int64](repeating: 50, count: 16), value: { $0 }, in: bounds)
        for tile in tiles where tile.rect.width > 0 && tile.rect.height > 0 {
            let ratio = max(tile.rect.width / tile.rect.height, tile.rect.height / tile.rect.width)
            XCTAssertLessThan(ratio, 12)
        }
    }
}

final class OrphanDetectionTests: XCTestCase {

    private let installed: Set<String> = [
        "com.anthropic.claudefordesktop",
        "com.microsoft.VSCode",
        "com.docker.docker"
    ]

    /// Squirrel puts the `<id>.ShipIt` directory next to the app's data.
    /// Treating it as a leftover of a removed program is a sure way to break updates.
    func testSubcomponentOfInstalledAppIsNotOrphan() {
        XCTAssertFalse(AppsService.isOrphan("com.anthropic.claudefordesktop.ShipIt", installedIDs: installed))
        XCTAssertFalse(AppsService.isOrphan("com.microsoft.VSCode.ShipIt", installedIDs: installed))
        XCTAssertFalse(AppsService.isOrphan("com.docker.docker", installedIDs: installed))
    }

    func testAppleAndToolCachesAreNeverOrphans() {
        XCTAssertFalse(AppsService.isOrphan("com.apple.Safari", installedIDs: []))
        XCTAssertFalse(AppsService.isOrphan("org.swift.swiftpm", installedIDs: []),
                       "This is the SwiftPM cache, not an app leftover")
    }

    func testGenuineOrphanIsDetected() {
        XCTAssertTrue(AppsService.isOrphan("com.wondershare.Installer", installedIDs: installed))
        XCTAssertTrue(AppsService.isOrphan("com.panic.Nova", installedIDs: installed))
    }

    func testNonReverseDNSNamesRejected() {
        // "Yandex.Disk.2" is a folder name, not a bundle identifier.
        XCTAssertFalse(AppsService.isBundleIdentifier("Yandex.Disk.2"))
        XCTAssertFalse(AppsService.isBundleIdentifier("Some.Folder.Name"))
        XCTAssertTrue(AppsService.isBundleIdentifier("com.panic.Nova"))
    }
}

final class BuildOutputFlagTests: XCTestCase {

    private func file(_ path: String) -> BigFile {
        BigFile(url: URL(fileURLWithPath: path), size: 1000, modified: Date())
    }

    func testFilesInsideBuildDirectoriesAreFlagged() {
        XCTAssertTrue(file("/Users/me/app/build/app/out/libflutter.so").isInsideBuildOutput)
        XCTAssertTrue(file("/Users/me/app/node_modules/dep/big.bin").isInsideBuildOutput)
        XCTAssertTrue(file("/Users/me/rust/target/release/binary").isInsideBuildOutput)
    }

    func testOrdinaryFilesAreNotFlagged() {
        XCTAssertFalse(file("/Users/me/Documents/dump.sql").isInsideBuildOutput)
        XCTAssertFalse(file("/Users/me/Desktop/Archive.zip").isInsideBuildOutput)
        XCTAssertFalse(file("/Users/me/build.sh").isInsideBuildOutput, "The file itself is not a directory")
    }
}

final class LastUsedFallbackTests: XCTestCase {

    /// An empty identifier must not lead to a lookup of "Library/Preferences/.plist".
    func testEmptyBundleIdentifierGivesNoDate() {
        XCTAssertNil(AppsService.approximateLastUse(bundleID: ""))
    }

    func testUnknownApplicationHasNoTrace() {
        XCTAssertNil(AppsService.approximateLastUse(bundleID: "com.definitely.not.installed.\(UUID().uuidString)"))
    }

    /// The preferences file exists, so the date must be found.
    func testPreferencesFileGivesDate() throws {
        let identifier = "com.devclean.test.\(UUID().uuidString)"
        let preferences = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Preferences/\(identifier).plist")
        defer { try? FileManager.default.removeItem(at: preferences) }

        try Data("test".utf8).write(to: preferences)
        let date = try XCTUnwrap(AppsService.approximateLastUse(bundleID: identifier))
        XCTAssertLessThan(abs(date.timeIntervalSinceNow), 30)
    }
}
