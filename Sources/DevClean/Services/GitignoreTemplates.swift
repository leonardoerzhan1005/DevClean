import Foundation

/// Minimal .gitignore files for each stack. Needed above all so that
/// the very first `git add -A` does not drag node_modules into the repository
/// and does not expose .env.
enum GitignoreTemplates {

    static let common = """
    # macOS
    .DS_Store
    .AppleDouble
    Thumbs.db

    # Secrets — never commit
    .env
    .env.*
    !.env.example
    *.pem
    *.key
    id_rsa
    .netrc

    # Editors
    .idea/
    .vscode/
    *.swp
    """

    private static let perEcosystem: [Ecosystem: String] = [
        .node: """
        node_modules/
        dist/
        build/
        coverage/
        .next/
        .nuxt/
        .svelte-kit/
        .turbo/
        .parcel-cache/
        npm-debug.log*
        yarn-error.log*
        """,
        .swiftPM: """
        .build/
        .swiftpm/
        *.xcuserstate
        """,
        .xcode: """
        DerivedData/
        build/
        Pods/
        *.xcarchive
        *.ipa
        *.dSYM.zip
        *.xcuserstate
        xcuserdata/
        *.xcscmblueprint
        """,
        .rust: """
        target/
        **/*.rs.bk
        """,
        .go: """
        bin/
        vendor/
        """,
        .python: """
        __pycache__/
        *.py[cod]
        .venv/
        venv/
        .pytest_cache/
        .mypy_cache/
        .ruff_cache/
        *.egg-info/
        """,
        .java: """
        build/
        target/
        .gradle/
        *.class
        local.properties
        """,
        .dotnet: """
        bin/
        obj/
        """,
        .flutter: """
        .dart_tool/
        build/
        .flutter-plugins*
        """,
        .php: """
        vendor/
        """,
        .ruby: """
        vendor/bundle/
        .bundle/
        """,
        .elixir: """
        _build/
        deps/
        """,
        .unity: """
        /Library/
        /Temp/
        /Obj/
        /Logs/
        /Build/
        /Builds/
        /UserSettings/
        /MemoryCaptures/
        *.csproj
        *.sln
        *.apk
        *.aab
        """,
        .terraform: """
        .terraform/
        *.tfstate
        *.tfstate.*
        """,
        .cpp: """
        build/
        cmake-build-*/
        *.o
        *.a
        """
    ]

    /// Engines that are not among the scanner's stacks: recognized by the project file in the root.
    /// Without these lines a game's first commit would drag in gigabytes of rebuildable files.
    private static let perMarker: [(suffix: String, title: String, block: String)] = [
        (".uproject", "Unreal Engine", """
        /Binaries/
        /Intermediate/
        /DerivedDataCache/
        /Saved/
        /Build/
        /.vs/
        Plugins/*/Binaries/
        Plugins/*/Intermediate/
        *.sln
        *.xcworkspace
        *.VC.db
        *.opensdf
        *.sdf
        *.suo
        """),
        (".godot", "Godot", """
        .godot/
        .import/
        export_presets.cfg
        """)
    ]

    /// `rootFiles` — file names in the project root: engine blocks are added based on them.
    static func content(for ecosystems: [Ecosystem], rootFiles: [String] = []) -> String {
        var blocks = [common]
        for ecosystem in ecosystems {
            if let block = perEcosystem[ecosystem] {
                blocks.append("# \(ecosystem.title)\n" + block)
            }
        }
        for marker in perMarker where rootFiles.contains(where: { $0.hasSuffix(marker.suffix) }) {
            blocks.append("# \(marker.title)\n" + marker.block)
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }
}
