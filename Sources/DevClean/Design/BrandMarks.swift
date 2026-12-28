import AppKit
import SwiftUI

/// The GitHub and GitLab marks. The files are taken unchanged from the companies' own icon sets:
/// `primer/octicons` (mark-github-24.svg) and `gitlab-org/gitlab-svgs` (tanuki.svg).
/// These are trademarks: we use them only to show which server a project lives on,
/// leave the shape alone and draw them in one color, like the rest of the row's text.
enum BrandMarks {

    private static let github = ##"""
        <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="M10.226 17.284c-2.965-.36-5.054-2.493-5.054-5.256 0-1.123.404-2.336 1.078-3.144-.292-.741-.247-2.314.09-2.965.898-.112 2.111.36 2.83 1.01.853-.269 1.752-.404 2.853-.404 1.1 0 1.999.135 2.807.382.696-.629 1.932-1.1 2.83-.988.315.606.36 2.179.067 2.942.72.854 1.101 2 1.101 3.167 0 2.763-2.089 4.852-5.098 5.234.763.494 1.28 1.572 1.28 2.807v2.336c0 .674.561 1.056 1.235.786 4.066-1.55 7.255-5.615 7.255-10.646C23.5 6.188 18.334 1 11.978 1 5.62 1 .5 6.188.5 12.545c0 4.986 3.167 9.12 7.435 10.669.606.225 1.19-.18 1.19-.786V20.63a2.9 2.9 0 0 1-1.078.224c-1.483 0-2.359-.808-2.987-2.313-.247-.607-.517-.966-1.034-1.033-.27-.023-.359-.135-.359-.27 0-.27.45-.471.898-.471.652 0 1.213.404 1.797 1.235.45.651.921.943 1.483.943.561 0 .92-.202 1.437-.719.382-.381.674-.718.944-.943"/></svg>
        """##

    private static let gitlab = ##"""
        <svg width="16" height="16" viewBox="0 0 16 16" xmlns="http://www.w3.org/2000/svg"><path fill-rule="evenodd" clip-rule="evenodd" d="m14.329 6.922-.02-.053-1.239-3.232-.668 2.044-.337 1.035H3.936L3.598 5.68l-.667-2.043-1.24 3.237-.005.01-.004.01-.018.045a2.543 2.543 0 0 0 .848 2.93l.005.004.01.008.01.008.009.006 3.302 2.474.004.004 1.644 1.242.5.379.501-.379 1.644-1.242.006-.004 3.325-2.489.007-.005.009-.007a2.543 2.543 0 0 0 .844-2.939l-.003-.008Zm.053 4.152-3.337 2.497-1.643 1.242-.999.755a.675.675 0 0 1-.813 0l-.999-.755-1.643-1.242-3.313-2.483-.018-.014-.008-.006A4.043 4.043 0 0 1 .267 6.395l.023-.057 1.9-4.963.013-.033.081-.212.023-.06.158-.413A.565.565 0 0 1 2.941.3a.576.576 0 0 1 .613.415l.134.41.005.017.078.239.011.033 1.242 3.802h5.953l1.241-3.802.011-.033.078-.24.006-.016.133-.41a.575.575 0 0 1 1.088-.058l.157.409.025.064.08.211.013.033 1.903 4.963.022.058a4.043 4.043 0 0 1-1.343 4.671l-.01.008Z" fill="#000"/></svg>
        """##

    private static var cache: [GitAccount.Kind: NSImage] = [:]
    private static let lock = NSLock()

    /// The server's mark, or `nil` if the server is not recognized.
    static func image(for kind: GitAccount.Kind) -> NSImage? {
        let source: String
        switch kind {
        case .github: source = github
        case .gitlab: source = gitlab
        case .other: return nil
        }
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[kind] { return cached }
        guard let image = render(svg: source, template: true) else { return nil }
        cache[kind] = image
        return image
    }

    /// An image from SVG text. Re-rendered with size to spare: that way the mark
    /// looks the same in the window and in a snapshot. `template` — tint with the text color.
    static func render(svg: String, template: Bool) -> NSImage? {
        guard let vector = NSImage(data: Data(svg.utf8)), vector.isValid else { return nil }
        let side: CGFloat = 128
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            vector.draw(in: rect)
            return true
        }
        image.isTemplate = template
        return image
    }
}

/// Technology marks: they make a project's stack recognizable at a glance.
enum StackIcons {

    private static let files: [Ecosystem: String] = [
        .node: "nodejs", .swiftPM: "swift", .xcode: "xcode", .rust: "rust", .go: "go",
        .python: "python", .java: "java", .dotnet: "dotnetcore", .flutter: "flutter",
        .php: "php", .ruby: "ruby", .elixir: "elixir", .unity: "unity", .unreal: "unrealengine",
        .godot: "godot", .terraform: "terraform", .cpp: "cplusplus"
    ]

    /// Black marks are invisible on a dark window — we tint them with the text color. The shape stays the same.
    static let monochrome: Set<Ecosystem> = [.rust, .unity, .unreal]

    private static var cache: [Ecosystem: NSImage] = [:]
    private static let lock = NSLock()

    static func image(for ecosystem: Ecosystem) -> NSImage? {
        guard let name = files[ecosystem], let source = StackIconData.svg[name] else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[ecosystem] { return cached }
        guard let image = BrandMarks.render(svg: source, template: monochrome.contains(ecosystem)) else { return nil }
        cache[ecosystem] = image
        return image
    }
}

/// A stack mark. If the stack has no mark — the previous system symbol.
struct StackIcon: View {
    var ecosystem: Ecosystem
    var size: CGFloat = 18

    var body: some View {
        if let image = StackIcons.image(for: ecosystem) {
            Image(nsImage: image)
                .renderingMode(StackIcons.monochrome.contains(ecosystem) ? .template : .original)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityLabel(ecosystem.title)
        } else {
            Image(systemName: ecosystem.symbol)
                .font(.system(size: size * 0.78))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: size, height: size)
        }
    }
}

/// The server's mark in a row: quiet, in the color of the surrounding text.
struct ServerMark: View {
    var kind: GitAccount.Kind
    var size: CGFloat = 12

    var body: some View {
        if let image = BrandMarks.image(for: kind) {
            Image(nsImage: image)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .accessibilityLabel(kind == .github ? "GitHub" : "GitLab")
        }
    }
}
