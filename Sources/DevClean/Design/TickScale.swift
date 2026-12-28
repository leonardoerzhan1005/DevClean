import SwiftUI

// The shared language of "Overview" and "My Activity": macOS system icons
// and scales made of separate ticks.

/// A macOS system icon from the same series as the disk in `DiskStrip`.
/// Taken from the system on the fly rather than shipped in the bundle.
struct SystemIcon: View {
    var name: String
    /// An SF Symbol in case the system has no such icon.
    var fallback: String
    var size: CGFloat = 40

    var body: some View {
        if let icon = Self.icon(name) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: fallback)
                .font(.system(size: size * 0.65))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.accentSoft)
                .frame(width: size, height: size)
        }
    }

    /// The section icon — the same on every screen.
    static func name(for section: AppSection) -> String {
        switch section {
        case .projects: return "FullTrashIcon"
        case .caches: return "UtilitiesFolder"
        case .simulators: return "com.apple.iphone-x-1"
        case .findings: return "MultipleItemsIcon"
        case .git: return "GenericNetworkIcon"
        case .diskMap: return disk
        case .bigFiles: return "GenericDocumentIcon"
        case .apps: return "ApplicationsFolderIcon"
        case .system: return "LibraryFolderIcon"
        default: return "TrashIcon"
        }
    }

    static let disk = "/System/Library/Extensions/IOStorageFamily.kext/Contents/Resources/Internal.icns"

    private static let folder = "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/"
    private static var cache: [String: NSImage] = [:]

    /// Redrawn in plain sRGB: system icons can be in an extended
    /// brightness range, and the whole screen looks pale next to them.
    private static func icon(_ name: String) -> NSImage? {
        cached(name) { NSImage(contentsOfFile: name.hasPrefix("/") ? name : folder + name + ".icns") }
    }

    /// A file or app icon in the same sRGB.
    static func image(forFile path: String) -> NSImage? {
        cached("file:" + path) { NSWorkspace.shared.icon(forFile: path) }
    }

    private static func cached(_ name: String, load: () -> NSImage?) -> NSImage? {
        if let ready = cache[name] { return ready }
        guard let source = load(),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 256, height: 256, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        source.draw(in: NSRect(x: 0, y: 0, width: 256, height: 256))
        NSGraphicsContext.current = previous
        guard let drawn = context.makeImage() else { return nil }
        let icon = NSImage(cgImage: drawn, size: NSSize(width: 128, height: 128))
        cache[name] = icon
        return icon
    }
}

/// A colored segment of the scale: a fraction of the whole, 0…1.
struct TickSegment {
    var share: Double
    var color: Color

    static let empty = Color.primary.opacity(0.13)

    /// The color of each tick. Ticks are not cut in half, and a small but
    /// nonzero fraction gets at least one.
    static func colors(_ segments: [TickSegment], count: Int) -> [Color] {
        var result: [Color] = []
        var edge = 0.0
        for segment in segments where segment.share > 0 {
            edge += segment.share
            let end = max(result.count + 1, Int((edge * Double(count)).rounded()))
            while result.count < min(end, count) { result.append(segment.color) }
        }
        return result + Array(repeating: empty, count: max(0, count - result.count))
    }
}

/// A bar with tick marks.
struct TickBar: View {
    var segments: [TickSegment]

    var body: some View {
        Canvas { context, size in
            let count = max(1, Int(size.width / 7))
            let step = size.width / CGFloat(count)
            for (index, color) in TickSegment.colors(segments, count: count).enumerated() {
                let rect = CGRect(x: CGFloat(index) * step, y: 0, width: step - 1.5, height: size.height)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The same scale rolled into a ring, with a number inside.
struct TickRing: View {
    var segments: [TickSegment]
    var title: String
    var caption: String

    var body: some View {
        ZStack {
            Canvas { context, size in
                let count = 72
                let colors = TickSegment.colors(segments, count: count)
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for color in colors {
                    let rect = CGRect(x: -2.4, y: -size.height / 2, width: 4.8, height: 16)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
                    context.rotate(by: .degrees(360 / Double(count)))
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .numeric()
                    .contentTransition(.numericText())
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 24)
        }
        .accessibilityElement(children: .combine)
    }
}

struct LegendDot: View {
    var color: Color
    var title: String
    var value: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
            if let value { Text(value).foregroundStyle(Theme.textPrimary).numeric() }
        }
        .font(.callout)
        .foregroundStyle(Theme.textSecondary)
        .accessibilityElement(children: .combine)
    }
}

extension ProjectLayer {
    /// Blue — what comes back with a command; gray — your own; amber — unknown.
    var tickColor: Color {
        switch self {
        case .build: return Theme.accent
        case .dependencies: return .hex(0x8DB8FF)
        case .source: return Color.primary.opacity(0.8)
        case .assets: return Color.primary.opacity(0.52)
        case .history: return Color.primary.opacity(0.3)
        case .artifacts: return .hex(0x5B6FC0)
        case .environment: return .hex(0x39457A)
        case .unknown: return Theme.warn
        }
    }
}

/// A row that wraps items onto a new line when they don't fit.
struct FlowRow: Layout {
    var spacing: CGFloat = 16
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let result = arrange(width: width, subviews: subviews)
        return CGSize(width: width.isFinite ? width : result.width, height: result.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                  proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += line + lineSpacing
                line = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (points, widest, y + line)
    }
}
