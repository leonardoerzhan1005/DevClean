import XCTest
@testable import DevClean

/// The most critical part of the app: these are the rules that decide
/// what gets deleted. A mistake here costs the user their source code.
final class JunkRulesTests: XCTestCase {

    func testUnconditionalRuleMatchesWithoutMarkers() {
        let rule = JunkRules.match(dirName: "node_modules", markers: [])
        XCTAssertEqual(rule?.dirName, "node_modules")
        XCTAssertEqual(rule?.ecosystem, .node)
        XCTAssertEqual(rule?.confidence, .high)
    }

    func testUnknownDirectoryIsNeverJunk() {
        XCTAssertNil(JunkRules.match(dirName: "src", markers: ["package.json"]))
        XCTAssertNil(JunkRules.match(dirName: "app", markers: ["package.json"]))
        XCTAssertNil(JunkRules.match(dirName: "Sources", markers: ["Package.swift"]))
    }

    func testBuildRequiresMarker() {
        // A bare build directory with no sign of a build system must not be touched:
        // it may be an ordinary folder with source code.
        XCTAssertNil(JunkRules.match(dirName: "build", markers: []))
        XCTAssertNil(JunkRules.match(dirName: "build", markers: ["README.md"]))

        XCTAssertEqual(JunkRules.match(dirName: "build", markers: ["build.gradle"])?.ecosystem, .java)
        XCTAssertEqual(JunkRules.match(dirName: "build", markers: ["pubspec.yaml"])?.ecosystem, .flutter)
        XCTAssertEqual(JunkRules.match(dirName: "build", markers: ["CMakeLists.txt"])?.ecosystem, .cpp)
    }

    func testTargetBelongsToRustOrMaven() {
        XCTAssertEqual(JunkRules.match(dirName: "target", markers: ["Cargo.toml"])?.ecosystem, .rust)
        XCTAssertEqual(JunkRules.match(dirName: "target", markers: ["pom.xml"])?.ecosystem, .java)
        XCTAssertNil(JunkRules.match(dirName: "target", markers: ["package.json"]))
    }

    func testVendorDependsOnLanguage() {
        XCTAssertEqual(JunkRules.match(dirName: "vendor", markers: ["composer.json"])?.ecosystem, .php)
        XCTAssertEqual(JunkRules.match(dirName: "vendor", markers: ["Gemfile"])?.ecosystem, .ruby)
        XCTAssertNil(JunkRules.match(dirName: "vendor", markers: []))
    }

    func testUnityLibraryOnlyWithProjectSettings() {
        XCTAssertEqual(JunkRules.match(dirName: "Library", markers: ["ProjectSettings"])?.ecosystem, .unity)
        XCTAssertNil(JunkRules.match(dirName: "Library", markers: []))
    }

    func testDistRequiresPackageJson() {
        XCTAssertNil(JunkRules.match(dirName: "dist", markers: []))
        XCTAssertEqual(JunkRules.match(dirName: "dist", markers: ["package.json"])?.confidence, .medium)
    }

    /// The order of CleanConfidence cases decides what goes into "quick cleanup".
    /// The condition in the model is `confidence >= .medium`.
    func testConfidenceOrdering() {
        XCTAssertTrue(CleanConfidence.high >= .medium)
        XCTAssertTrue(CleanConfidence.medium >= .medium)
        XCTAssertFalse(CleanConfidence.low >= .medium)
        XCTAssertTrue(CleanConfidence.low < CleanConfidence.high)
    }

    func testEveryRuleHasRestoreHint() {
        for rule in JunkRules.all {
            XCTAssertFalse(rule.restoreHint.isEmpty, "No hint for \(rule.dirName)")
        }
    }

    /// Key invariant: a name that may belong to source code
    /// must require a project marker. Otherwise "obj" with 3D models or
    /// a hand-written "build" would be deleted as junk.
    func testAmbiguousNamesAlwaysRequireMarker() {
        let ambiguous: Set<String> = ["build", "dist", "bin", "obj", "env", "vendor",
                                      "target", "Library", "Temp", "Obj", "deps", "coverage"]
        for rule in JunkRules.all where ambiguous.contains(rule.dirName) {
            XCTAssertFalse(rule.requiresMarker.isEmpty,
                           "Rule \(rule.dirName) (\(rule.ecosystem)) fires without a project marker")
        }
    }

    func testDotnetObjNeedsProjectFile() {
        XCTAssertNil(JunkRules.match(dirName: "obj", markers: []))
        XCTAssertNil(JunkRules.match(dirName: "obj", markers: ["package.json"]))
        XCTAssertEqual(JunkRules.match(dirName: "obj", markers: [".csproj"])?.ecosystem, .dotnet)
    }

    /// The directories the walk does not enter must cover the biggest space hogs.
    func testNeverDescendCoversHeavyDirectories() {
        for name in ["node_modules", ".git", "Pods", "target", ".build", ".venv"] {
            XCTAssertTrue(JunkRules.neverDescend.contains(name), "\(name) is not in the skip list")
        }
    }
}
