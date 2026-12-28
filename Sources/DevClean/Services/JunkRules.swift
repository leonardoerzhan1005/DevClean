import Foundation

/// The rule "this directory is generated junk".
struct JunkRule {
    let dirName: String
    let ecosystem: Ecosystem
    let confidence: CleanConfidence
    let restoreHint: String
    /// If non-empty — the rule fires only when the project root has
    /// one of these markers. Protects against wiping someone else's `build/` or `vendor/`.
    let requiresMarker: [String]

    /// Downloaded from the network — dependencies; everything else is built in place.
    var layer: ProjectLayer { JunkRules.dependencyDirs.contains(dirName) ? .dependencies : .build }

    init(_ dirName: String,
         _ ecosystem: Ecosystem,
         _ confidence: CleanConfidence,
         restore: String,
         requires: [String] = []) {
        self.dirName = dirName
        self.ecosystem = ecosystem
        self.confidence = confidence
        self.restoreHint = restore
        self.requiresMarker = requires
    }
}

enum JunkRules {

    static let all: [JunkRule] = [
        // JavaScript / TypeScript
        JunkRule("node_modules", .node, .high, restore: "npm install"),
        JunkRule(".next", .node, .high, restore: "next build", requires: ["package.json"]),
        JunkRule(".nuxt", .node, .high, restore: "nuxt build", requires: ["package.json"]),
        JunkRule(".svelte-kit", .node, .high, restore: "vite build", requires: ["package.json"]),
        JunkRule(".angular", .node, .high, restore: "ng build", requires: ["package.json"]),
        JunkRule(".turbo", .node, .high, restore: "turbo build", requires: ["package.json"]),
        JunkRule(".parcel-cache", .node, .high, restore: "parcel build", requires: ["package.json"]),
        JunkRule(".vite", .node, .high, restore: "vite", requires: ["package.json"]),
        JunkRule("dist", .node, .medium, restore: "npm run build", requires: ["package.json"]),
        JunkRule("coverage", .node, .high, restore: "npm test", requires: ["package.json"]),
        JunkRule(".expo", .node, .high, restore: "expo start", requires: ["package.json"]),
        JunkRule("storybook-static", .node, .medium, restore: "npm run build-storybook", requires: ["package.json"]),

        // Swift / Apple
        JunkRule(".build", .swiftPM, .high, restore: "swift build", requires: ["Package.swift"]),
        JunkRule("DerivedData", .xcode, .high, restore: "a build in Xcode"),
        JunkRule("Pods", .xcode, .medium, restore: "pod install", requires: ["Podfile"]),
        JunkRule("Carthage", .xcode, .medium, restore: "carthage bootstrap", requires: ["Cartfile"]),

        // Rust
        JunkRule("target", .rust, .high, restore: "cargo build", requires: ["Cargo.toml"]),

        // Go
        JunkRule("bin", .go, .low, restore: "go build", requires: ["go.mod"]),

        // Python
        JunkRule(".venv", .python, .medium, restore: "python -m venv .venv && pip install -r requirements.txt"),
        JunkRule("venv", .python, .medium, restore: "python -m venv venv"),
        JunkRule("env", .python, .low, restore: "python -m venv env", requires: ["requirements.txt", "pyproject.toml"]),
        JunkRule("__pycache__", .python, .high, restore: "recreated on run"),
        JunkRule(".pytest_cache", .python, .high, restore: "pytest"),
        JunkRule(".mypy_cache", .python, .high, restore: "mypy"),
        JunkRule(".ruff_cache", .python, .high, restore: "ruff"),
        JunkRule(".tox", .python, .high, restore: "tox"),
        JunkRule(".ipynb_checkpoints", .python, .high, restore: "Jupyter"),

        // JVM
        JunkRule("target", .java, .high, restore: "mvn package", requires: ["pom.xml"]),
        JunkRule("build", .java, .high, restore: "./gradlew build", requires: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]),
        JunkRule(".gradle", .java, .high, restore: "./gradlew build", requires: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]),

        // Flutter / Dart
        JunkRule(".dart_tool", .flutter, .high, restore: "flutter pub get", requires: ["pubspec.yaml"]),
        JunkRule("build", .flutter, .high, restore: "flutter build", requires: ["pubspec.yaml"]),

        // .NET
        // A marker is required: "obj" also occurs as a folder with .obj 3D models
        JunkRule("obj", .dotnet, .high, restore: "dotnet build",
                 requires: [".csproj", ".sln", "global.json"]),
        JunkRule("bin", .dotnet, .medium, restore: "dotnet build", requires: ["global.json"]),

        // PHP / Ruby / Elixir
        JunkRule("vendor", .php, .medium, restore: "composer install", requires: ["composer.json"]),
        JunkRule("vendor", .ruby, .medium, restore: "bundle install", requires: ["Gemfile"]),
        JunkRule("_build", .elixir, .high, restore: "mix compile", requires: ["mix.exs"]),
        JunkRule("deps", .elixir, .high, restore: "mix deps.get", requires: ["mix.exs"]),

        // Unity
        JunkRule("Library", .unity, .high, restore: "Unity rebuilds it", requires: ["ProjectSettings"]),
        JunkRule("Temp", .unity, .high, restore: "Unity rebuilds it", requires: ["ProjectSettings"]),
        JunkRule("Obj", .unity, .high, restore: "Unity rebuilds it", requires: ["ProjectSettings"]),

        // Terraform / C++
        JunkRule(".terraform", .terraform, .medium, restore: "terraform init"),
        JunkRule("cmake-build-debug", .cpp, .high, restore: "cmake --build"),
        JunkRule("cmake-build-release", .cpp, .high, restore: "cmake --build"),
        JunkRule("build", .cpp, .medium, restore: "cmake --build", requires: ["CMakeLists.txt"])
    ]

    static let dependencyDirs: Set<String> = [
        "node_modules", "Pods", "Carthage", ".venv", "venv", "env", "vendor", "deps", ".terraform"
    ]

    /// Index by directory name — so the walk does not scan the array.
    static let byDirName: [String: [JunkRule]] = Dictionary(grouping: all, by: \.dirName)

    /// Pick a rule for a directory, taking the markers in the project root into account.
    static func match(dirName: String, markers: Set<String>) -> JunkRule? {
        guard let candidates = byDirName[dirName] else { return nil }
        // Rules with an explicit marker first — they are more precise.
        let withMarker = candidates.filter { !$0.requiresMarker.isEmpty }
        for rule in withMarker where rule.requiresMarker.contains(where: markers.contains) {
            return rule
        }
        return candidates.first { $0.requiresMarker.isEmpty }
    }

    /// Directories we never descend into during the walk.
    static let neverDescend: Set<String> = [
        "node_modules", ".git", ".build", "Pods", "target", "DerivedData",
        ".venv", "venv", "__pycache__", ".gradle", "vendor", "Library",
        ".next", ".nuxt", ".svelte-kit", ".dart_tool", "_build", "deps",
        ".terraform", ".tox", ".angular", ".turbo", "Carthage", ".expo"
    ]
}

/// Markers by which a directory counts as a project.
enum ProjectMarkers {
    static let fileMarkers: [String: Ecosystem] = [
        "package.json": .node,
        "deno.json": .node,
        "bun.lockb": .node,
        "Package.swift": .swiftPM,
        "Cargo.toml": .rust,
        "go.mod": .go,
        "pyproject.toml": .python,
        "requirements.txt": .python,
        "Pipfile": .python,
        "setup.py": .python,
        "pubspec.yaml": .flutter,
        "pom.xml": .java,
        "build.gradle": .java,
        "build.gradle.kts": .java,
        "settings.gradle": .java,
        "settings.gradle.kts": .java,
        "Gemfile": .ruby,
        "composer.json": .php,
        "mix.exs": .elixir,
        "CMakeLists.txt": .cpp,
        "main.tf": .terraform,
        "project.godot": .godot,
        "Podfile": .xcode
    ]

    static let suffixMarkers: [String: Ecosystem] = [
        ".xcodeproj": .xcode,
        ".xcworkspace": .xcode,
        ".csproj": .dotnet,
        ".sln": .dotnet,
        ".uproject": .unreal
    ]

    static let dirMarkers: [String: Ecosystem] = [
        "ProjectSettings": .unity
    ]

    /// Engines go first: a project is recognized in the list by its first stack.
    private static let engines: [Ecosystem] = [.unreal, .unity, .godot, .flutter]

    /// Files the engine creates itself for the code editor. They are not the project's stack:
    /// an Unreal game is not an "Xcode project" and not ".NET", even though it contains .xcworkspace and .sln.
    private static let generatedBy: [Ecosystem: Set<Ecosystem>] = [
        .unreal: [.xcode, .dotnet],
        .unity: [.dotnet]
    ]

    /// Returns the ecosystems found and the set of marker names in the directory.
    static func inspect(contents: [String]) -> (ecosystems: [Ecosystem], markers: Set<String>) {
        var found: [Ecosystem] = []
        var markers: Set<String> = []

        for name in contents {
            if let eco = fileMarkers[name] {
                markers.insert(name)
                if !found.contains(eco) { found.append(eco) }
            }
            if let eco = dirMarkers[name] {
                markers.insert(name)
                if !found.contains(eco) { found.append(eco) }
            }
            for (suffix, eco) in suffixMarkers where name.hasSuffix(suffix) {
                markers.insert(suffix)
                if !found.contains(eco) { found.append(eco) }
            }
        }
        for (engine, generated) in generatedBy where found.contains(engine) {
            found.removeAll { generated.contains($0) }
        }
        let first = engines.filter(found.contains)
        found = first + found.filter { !first.contains($0) }
        return (found, markers)
    }
}
