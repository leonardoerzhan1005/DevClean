import Foundation

/// Which layer a file or folder inside a project belongs to.
/// The rules read at a glance: name or extension → layer. No guessing —
/// anything not in the lists honestly stays "unrecognized".
enum LayerRules {

    /// A file's layer by name and extension.
    static func layer(forFile name: String) -> ProjectLayer {
        let lower = name.lowercased()
        if environmentFiles.contains(lower) { return .environment }
        if sourceNames.contains(lower) || lower.hasPrefix(".env") { return .source }
        guard let dot = lower.lastIndex(of: "."), dot != lower.startIndex else {
            // A file with a leading dot and no extension is a config: .gitignore, .npmrc.
            return lower.hasPrefix(".") ? .source : .unknown
        }
        return byExtension[String(lower[lower.index(after: dot)...])] ?? .unknown
    }

    /// The layer a folder assigns to all its contents. `nil` — an ordinary folder,
    /// files inside are sorted one by one.
    static func layer(forDirectory name: String) -> ProjectLayer? {
        let lower = name.lowercased()
        if environmentDirs.contains(lower) { return .environment }
        guard let dot = lower.lastIndex(of: "."), dot != lower.startIndex else { return nil }
        return byDirectorySuffix[String(lower[lower.index(after: dot)...])]
    }

    // MARK: Lists

    private static let environmentDirs: Set<String> = [
        ".idea", ".vscode", ".vs", ".fleet", ".cursor", ".history", ".swiftpm",
        "xcuserdata", "usersettings", "logs"
    ]

    private static let environmentFiles: Set<String> = [".ds_store", "thumbs.db", "desktop.ini"]

    private static let sourceNames: Set<String> = [
        "makefile", "dockerfile", "license", "readme", "changelog", "authors", "notice",
        "podfile", "gemfile", "rakefile", "procfile", "cartfile", "brewfile", "fastfile",
        "appfile", "matchfile", "gradlew", "mvnw", "codeowners", "jenkinsfile", "vagrantfile"
    ]

    private static let byDirectorySuffix: [String: ProjectLayer] = [
        "xcarchive": .artifacts, "app": .artifacts, "framework": .artifacts,
        "xcframework": .artifacts, "dsym": .artifacts,
        "xcassets": .assets, "scnassets": .assets,
        "xcodeproj": .source, "xcworkspace": .source, "playground": .source
    ]

    private static let byExtension: [String: ProjectLayer] = {
        var table: [String: ProjectLayer] = [:]
        func add(_ layer: ProjectLayer, _ list: String) {
            for item in list.split(separator: " ") { table[String(item)] = layer }
        }
        // Code and text configs: what is written by hand.
        add(.source, """
            swift m mm h hh hpp c cc cpp cxx cs java kt kts scala groovy gradle js jsx mjs cjs ts tsx \
            vue svelte astro py pyi ipynb rb erb php go rs dart ex exs erl hs lua pl r jl zig nim \
            sh bash zsh fish ps1 bat cmd html htm css scss sass less json jsonc json5 yaml yml toml \
            ini cfg conf xml plist entitlements xcconfig pbxproj xcscheme xcworkspacedata storyboard \
            xib strings stringsdict xcstrings md mdx txt rst adoc tex sql graphql gql proto tf tfvars \
            hcl cmake mk lock resolved sum mod properties shader hlsl glsl metal cginc compute \
            uproject uplugin csproj sln vcxproj props targets resx razor cshtml ejs hbs pug twig \
            gd gdshader godot cfg template tpl
            """)
        // Assets and data: unique and heavy, no command brings them back.
        add(.assets, """
            png jpg jpeg gif webp heic heif bmp tiff tif ico icns svg psd psb ai sketch fig xd tga exr \
            hdr dds ktx ktx2 astc pvr wav mp3 ogg m4a aac flac aiff aif caf mid mp4 mov m4v avi mkv \
            webm fbx obj blend blend1 glb gltf usd usda usdc usdz dae 3ds stl ply abc max ma mb c4d \
            ztl spp sbs sbsar uasset umap ubulk uexp unity prefab asset mat meta anim controller \
            physicmaterial cubemap flare fontsettings guiskin mask mixer overridecontroller playable \
            rendertexture spriteatlas terrainlayer lighting scn tscn tres res import ttf otf woff \
            woff2 eot csv tsv parquet feather arrow npy npz h5 hdf5 pkl pickle sqlite sqlite3 db \
            realm mdb dump onnx pt pth ckpt safetensors gguf tflite mlmodel mlpackage pdf doc docx \
            xls xlsx ppt pptx key pages numbers epub lottie riv atlas
            """)
        // Finished builds, archives and compiled binaries.
        add(.artifacts, """
            ipa apk aab dmg pkg msi exe zip tar gz tgz bz2 xz 7z rar jar war aar whl egg nupkg gem \
            deb rpm iso o a so dylib dll lib class pyc pdb wasm pak map
            """)
        // Traces left by tools at work.
        add(.environment, "log swp swo xcuserstate iml pid")
        return table
    }()
}
