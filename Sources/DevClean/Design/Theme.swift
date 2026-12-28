import SwiftUI
import AppKit

extension Color {
    /// A dynamic color that adapts to the light/dark theme on its own.
    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    /// Perceived luminance (sRGB, WCAG). It picks the glyph color
    /// on a colored tile: white on amber gives a contrast of about 2:1 —
    /// below the 3:1 minimum for non-text elements.
    var luminance: Double {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        func lin(_ v: CGFloat) -> Double {
            let d = Double(v)
            return d <= 0.03928 ? d / 12.92 : pow((d + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }

    /// Glyph color on top of a fill of this color.
    var onColor: Color {
        luminance > 0.42 ? Color.black.opacity(0.82) : .white
    }

    static func hex(_ value: UInt32, alpha: Double = 1) -> Color {
        Color(.sRGB,
              red: Double((value >> 16) & 0xFF) / 255,
              green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255,
              opacity: alpha)
    }
}

enum Theme {
    // The canvas is a flat fill, as in IntelliJ: the window background carries no meaning and
    // should not pretend to. The gradient and colored blobs are gone — in Int UI
    // color appears only where it means something: accent, status, branch.
    // The step names below lead to IntUI.swift, where their source is recorded.
    // "Ice": a graphite canvas with white glass poured over it. The color is
    // a single cold accent; sections differ by icon, not by weather.
    static let canvasTop = Color.hex(0x111318)
    static let canvasMid = Color.hex(0x0E1014)
    static let canvasBottom = Color.hex(0x0B0C10)

    static let canvas = LinearGradient(colors: [canvasTop, canvasMid, canvasBottom],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Int UI has no glow. The tokens are left transparent so the canvas
    /// layers did not have to be cut out of the layout one by one.
    static let aurora = Color.hex(0x0A7CFF).opacity(0.55)
    static let auroraWarm = Color.hex(0x2F5FD0).opacity(0.45)

    /// A card is not glass but a surface: its own opaque fill half a
    /// step lighter than the canvas, plus a border. A translucent film reads as
    /// a material and fights the dense list that all this was done for.
    static let card = IntUI.surface
    static let cardHover = IntUI.surfaceHover
    static let stroke = IntUI.border

    /// Almost no shadow: the surface is set apart by its border, not by lifting off the background.
    static let cardShadow = Color.black.opacity(0.0)

    /// Background of sheets and popovers — `Popup.background`.
    static let sheet = Color.hex(0x1A1D24)

    /// The unfilled part of the ring — Gray11 / Gray4, like `ProgressBar.trackColor`.
    static let ringTrack = Color.white.opacity(0.10)

    static let textPrimary = IntUI.text
    static let textSecondary = IntUI.textSecondary
    static let textTertiary = IntUI.textDisabled

    // The accent is blue #3574F0. It is the same color in both themes:
    // at JetBrains the surroundings change, not the accent.
    static let accent = IntUI.accent
    static let accentSoft = IntUI.accentText
    static let pink = Color.hex(0xA9B4FF)

    /// The signature gradient fill is gone — the button and the ring are painted
    /// with a flat accent. The type stays a gradient for the sake of the calling code.
    static let brandGradient = LinearGradient(colors: [Color.hex(0x0047FF), Color.hex(0x0A7CFF), Color.hex(0x00C8FF)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing)

    static let good = IntUI.success
    static let warn = IntUI.warning
    static let danger = IntUI.danger
    static let violet = Color.hex(0x7F8AFA)
    static let teal = IntUI.cyan

    /// Each section has its own color — the section is recognized by it in the sidebar.
    /// Section light: only cold shades of the same ice. It lights the
    /// icon from within rather than coloring the tile.
    static func sectionColor(_ section: AppSection) -> Color {
        switch section {
        case .dashboard, .activity, .settings: return accent
        case .projects, .repo, .git:           return .hex(0x7F8AFA)
        case .findings, .bigFiles:             return .hex(0x8E9AAF)
        case .caches, .system:                 return .hex(0x22C3EE)
        case .simulators, .apps:               return .hex(0x5A9BFF)
        case .diskMap:                         return .hex(0x7F8AFA)
        }
    }

    static func activityColor(_ level: ActivityLevel) -> Color {
        switch level {
        case .active: return good
        case .recent: return teal
        case .dormant: return accent
        case .stale: return warn
        case .abandoned: return danger
        }
    }

    static func confidenceColor(_ confidence: CleanConfidence) -> Color {
        switch confidence {
        case .high: return good
        case .medium: return warn
        case .low: return danger
        }
    }

    static func riskColor(_ risk: CacheRisk) -> Color {
        switch risk {
        case .safe: return good
        case .download: return warn
        case .careful: return danger
        }
    }

    static func ecosystemColor(_ eco: Ecosystem) -> Color {
        switch eco {
        case .node: return Color.hex(0x73B84B)
        case .swiftPM, .xcode: return Color.hex(0xF05138)
        case .rust: return Color.hex(0xD2954B)
        case .go: return Color.hex(0x35B8CE)
        case .python: return Color.hex(0x4B8BBE)
        case .java: return Color.hex(0xE07B39)
        case .dotnet: return Color.hex(0x7A5CD6)
        case .flutter: return Color.hex(0x45B3E0)
        case .php: return Color.hex(0x7A86B8)
        case .ruby: return Color.hex(0xCC342D)
        case .elixir: return Color.hex(0x9A7BFF)
        case .unity: return Color.hex(0x9AA0A6)
        case .unreal: return Color.hex(0xC8CDD3)
        case .godot: return Color.hex(0x478CBF)
        case .terraform: return Color.hex(0x844FBA)
        case .cpp: return Color.hex(0x5C8DBC)
        case .other: return Color.hex(0x8E99A8)
        }
    }

    static func categoryColor(_ category: DiskCategory) -> Color {
        switch category {
        case .junk: return Color.hex(0xF2545B)
        case .code: return Color.hex(0x4C8DFF)
        case .media: return Color.hex(0x9A7BFF)
        case .archive: return Color.hex(0xF5A524)
        case .diskImage: return Color.hex(0xE0663C)
        case .database: return Color.hex(0x2BC4C9)
        case .binary: return Color.hex(0xB4653E)
        case .model: return Color.hex(0xD94FA0)
        case .document: return Color.hex(0x35C77B)
        case .system: return Color.hex(0x7C8797)
        case .folder: return Color.hex(0x5A6B84)
        case .other: return Color.hex(0x8E99A8)
        }
    }

    /// Palette for the disk map tiles. Ordinary folders carry no meaning in the category
    /// color — at the top level of the home folder everything would be gray — so
    /// they get distinguishable shades, while meaningful types keep their own color.
    static let mapPalette: [Color] = [
        Color.hex(0x4C8DFF), Color.hex(0x9A7BFF), Color.hex(0x2BC4C9),
        Color.hex(0x35C77B), Color.hex(0xF5A524), Color.hex(0xE0663C),
        Color.hex(0x5C7CFA), Color.hex(0xD94FA0), Color.hex(0x60A5A8),
        Color.hex(0x8B72C4), Color.hex(0x4EA1D3), Color.hex(0xC08457)
    ]

    /// Tile color: junk and meaningful types get their own, other folders get
    /// a stable shade from the palette so neighboring tiles differ.
    static func tileColor(_ category: DiskCategory, index: Int) -> Color {
        switch category {
        case .folder, .system, .other:
            return mapPalette[abs(index) % mapPalette.count]
        default:
            return categoryColor(category)
        }
    }

    // MARK: Grid

    /// The spacing scale. There are no in-between values — if something "almost
    /// fits", take the neighboring step, not 11 or 13.
    enum Space {
        /// 4 — inside a row, between icon and label.
        static let xs: CGFloat = 4
        /// 8 — between list rows.
        static let s: CGFloat = 8
        /// 12 — inner padding of compact cards.
        static let m: CGFloat = 12
        /// 16 — inner padding of regular cards, between cards.
        static let l: CGFloat = 16
        /// 24 — between screen blocks, content margins.
        static let xl: CGFloat = 24
        /// 32 — top margin of a screen, large gaps.
        static let xxl: CGFloat = 32
    }

    /// Radii. All are squircles (`style: .continuous`), as in macOS.
    enum Radius {
        /// 8 — pills, checkboxes, small badges.
        static let xs: CGFloat = 8
        /// 12 — list rows, section icons.
        static let s: CGFloat = 12
        /// 18 — cards.
        static let m: CGFloat = 18
        /// 22 — large panels, floating bars.
        static let l: CGFloat = 22
    }

    static let corner: CGFloat = Radius.m
    /// Radius of small elements: list rows, icons, pills.
    static let cornerSmall: CGFloat = Radius.s

    // MARK: Typography

    /// Seven roles for the whole app. Hierarchy is built with weight and contrast,
    /// not with new sizes: an eighth role is always a sign that
    /// one of the seven was used in the wrong place.
    enum Typo {
        /// The screen's main title — the result the screen was opened for.
        static let display = Font.system(size: 28, weight: .semibold)
        /// Section title in the header.
        static let title = Font.system(size: 22, weight: .bold)
        /// Title of a block within a screen.
        static let section = Font.system(size: 15, weight: .semibold)
        /// Title of a list row or card.
        static let row = Font.system(size: 13, weight: .semibold)
        /// Body text.
        static let body = Font.system(size: 12, weight: .regular)
        /// Secondary text: paths, explanations, captions under a value.
        static let secondary = Font.system(size: 11, weight: .regular)
        /// Small caption: group labels, legends, service notes.
        static let caption = Font.system(size: 10, weight: .medium)

        /// A large numeric value. The size is set in place — this is
        /// the only role where it varies, because a screen's main figure
        /// and a figure in a tile carry different weight.
        static func metric(_ size: CGFloat) -> Font {
            .system(size: size, weight: .bold, design: .rounded)
        }

        /// Monospaced text: paths, commands, git output.
        static let mono = Font.system(size: 11, design: .monospaced)
    }

    // MARK: Motion

    /// Three springs for the whole app. Different durations in different places
    /// read as different apps, so the choice is only among these three.
    /// In headless modes (screenshot, text report) the window lives for
    /// a fraction of a second, and the appear animation catches the content at zero —
    /// an empty screen ends up in the file. Motion is simply off there.
    static let motionEnabled: Bool = !CommandLine.arguments.contains { arg in
        arg.hasPrefix("--snapshot") || arg == "--report"
    }

    enum Motion {
        /// Response to a click: checkbox, button, row expansion.
        static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.82)
        /// Content change: moving between sections, cards appearing.
        static let gentle = Animation.spring(response: 0.46, dampingFraction: 0.86)
        /// Hover and small state changes without a "spring".
        static let quick = Animation.easeOut(duration: 0.16)
    }

    // MARK: Glass

    /// Glass edge: catches light at the top, almost dissolves at the bottom. An even
    /// stroke around the whole perimeter makes a card a sticker, not a volume.
    static let glassEdge = LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.04)],
                                          startPoint: .top, endPoint: .bottom)

    static let glassEdgeLight = glassEdge

    /// Divider between rows inside a panel. A list should be one
    /// plane with thin lines, not a stack of separate cards.
    static let separator = IntUI.borderSubtle
}

/// Section background palette: each section has its own "weather", as in the big
/// cleaners — orange, turquoise, blue, magenta. Moving between
/// sections is a smooth change of gradient.
struct SectionPalette: Equatable {
    var top: UInt32
    var mid: UInt32
    var bottom: UInt32
    /// A bright spot in the bottom-right corner and a soft one in the top-left.
    var glow: UInt32
    var glowSoft: UInt32

    /// All sections share one graphite; only the shade of the cold
    /// light in the corners changes — barely noticeable, so the transition between sections feels alive
    /// but the window is not repainted entirely.
    static func of(_ section: AppSection) -> SectionPalette {
        let base = (top: UInt32(0x14181E), mid: UInt32(0x0C0E12), bottom: UInt32(0x060709))
        let (glow, soft): (UInt32, UInt32)
        switch section {
        case .dashboard, .settings, .activity: (glow, soft) = (0x7CD8FF, 0x5E7FA8)
        case .projects, .repo, .git:            (glow, soft) = (0x8AA8D8, 0x4F6F98)
        case .findings, .bigFiles:              (glow, soft) = (0xC8D8E8, 0x6F8FB8)
        case .caches, .system:                  (glow, soft) = (0x6FD0C8, 0x4F8FA0)
        case .simulators, .apps:                (glow, soft) = (0x8CC8FF, 0x4F7FB8)
        case .diskMap:                          (glow, soft) = (0x9FC4E8, 0x5E8FC8)
        }
        return .init(top: base.top, mid: base.mid, bottom: base.bottom, glow: glow, glowSoft: soft)
    }

    var bottomColor: Color { .hex(bottom) }
}

/// Window background: the section gradient plus two blurred spots of light in the corners.
struct CanvasBackground: View {
    var section: AppSection = .dashboard
    /// The main look is a black background with a living haze. `--purple` brings back
    /// the former purple gradient (for comparison in snapshots).
    static let black = !CommandLine.arguments.contains("--purple")
    static let mist = black

    private var palette: SectionPalette { SectionPalette.of(section) }

    /// A flat dark background: no spots of light or haze — nothing moves or
    /// draws the eye while the person reads the numbers.
    var body: some View {
        LinearGradient(colors: [Theme.canvasTop, Theme.canvasBottom], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

// MARK: - Modifiers

extension View {
    /// Digits must not jump when a value updates, and size columns must not
    /// drift apart by digit position.
    func numeric() -> some View {
        monospacedDigit()
    }

    /// A visible focus ring. `.buttonStyle(.plain)` removes the system one, and with
    /// full keyboard access it becomes unclear where you are.
    func focusRing(_ focused: Bool, radius: CGFloat = Theme.Radius.s) -> some View {
        overlay(
            // The ring is drawn inside the bounds with a thin line: a 2.5pt
            // outline pushed outside read as a second, more important
            // highlight and fought the section selection.
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.9), lineWidth: 1.5)
                .opacity(focused ? 1 : 0)
        )
    }

    /// Appearing with a slight rise. `index` staggers neighboring elements
    /// in time so a grid of cards lines up rather than flashing in.
    func appear(index: Int = 0) -> some View {
        modifier(AppearModifier(index: index))
    }

    /// Int UI has no glow: selection relies on fill, border and
    /// underline, not on a halo around the element. The modifier is left
    /// empty so it does not have to be dug out of forty places in the layout.
    func glow(_ color: Color, radius: CGFloat = 14, opacity: Double = 0.45) -> some View {
        self
    }
}

struct AppearModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .onAppear {
                guard !reduceMotion, Theme.motionEnabled else { shown = true; return }
                withAnimation(Theme.Motion.gentle.delay(Double(index) * 0.045)) {
                    shown = true
                }
            }
    }
}

// MARK: - Card

/// Glass: a frosted film the canvas shows through. Not a fill of its own
/// color — the material is the system one, so the card takes the tone of the gradient beneath it
/// and ends up warmer in the window's top-left corner than in the bottom-right.
struct GlassPanel: View {
    var radius: CGFloat = Theme.Radius.m
    var highlighted: Bool = false
    var elevated: Bool = true

    /// An opaque surface and a thin border. No glass, highlights or
    /// shadows: the card is set apart from the background by tone alone.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(Theme.card)
            .overlay(shape.strokeBorder(highlighted ? Theme.accent.opacity(0.7) : Theme.stroke,
                                        lineWidth: highlighted ? 1.5 : 1))
    }
}

struct CardBackground: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var padding: CGFloat = Theme.Space.l
    var radius: CGFloat = Theme.Radius.m
    var highlighted: Bool = false
    /// A list row responds to the pointer: it lightens a little and lifts.
    /// Without this a long list looks like a table, not a row of objects.
    var hoverable: Bool = false

    @State private var hovering = false

    func body(content: Content) -> some View {
        let lifted = hoverable && hovering && !reduceMotion
        content
            .padding(padding)
            .background(
                ZStack {
                    GlassPanel(radius: radius, highlighted: highlighted)
                    // The hover highlight is a separate layer on top, so the
                    // material is not rebuilt on every pointer move.
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Theme.cardHover)
                        .opacity(lifted && !highlighted ? 0.6 : 0)
                }
            )
            .offset(y: lifted ? -1 : 0)
            .animation(Theme.Motion.quick, value: hovering)
            .onHover { if hoverable { hovering = $0 } }
    }
}

extension View {
    /// Padding comes from the scale: 12 — a dense row, 16 — a regular card,
    /// 24 — a large block with its own inner layout.
    func card(padding: CGFloat = Theme.Space.l,
              radius: CGFloat = Theme.Radius.m,
              highlighted: Bool = false,
              hoverable: Bool = false) -> some View {
        modifier(CardBackground(padding: padding, radius: radius,
                                highlighted: highlighted, hoverable: hoverable))
    }
}

/// A row's column set. Chosen by list width and the same for all
/// rows at once — otherwise neighboring rows differ in what they show.
enum RowDensity {
    case full, medium, compact

    init(contentWidth: CGFloat) {
        switch contentWidth {
        case 920...:    self = .full
        case 740..<920: self = .medium
        default:        self = .compact
        }
    }

    var showsWeight: Bool { self == .full }
    var showsActivity: Bool { self != .compact }
    /// When space is tight, stack labels go first: the problem matters more than the language.
    var ecosystemPills: Int {
        switch self {
        case .full: return 3
        case .medium: return 2
        case .compact: return 0
        }
    }
    var issuePills: Int { self == .full ? 2 : 1 }
}

/// List panel: a title above it, rows inside one glass
/// plane separated by hairlines. Each row used to be
/// a separate card with its own shadow — a dozen and a half objects on screen
/// read as a pile, not a list.
struct PanelList<Item: Identifiable, Row: View>: View {
    var title: String? = nil
    var trailing: AnyView? = nil
    var items: [Item]
    var rowPadding: CGFloat = Theme.Space.m
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if title != nil || trailing != nil {
                HStack {
                    if let title {
                        Text(title)
                            .font(Theme.Typo.section)
                            .foregroundStyle(Theme.textPrimary)
                    }
                    Spacer()
                    if let trailing { trailing }
                }
            }

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    row(item)
                        .padding(.horizontal, rowPadding)
                        .padding(.vertical, rowPadding - 2)
                    if index < items.count - 1 {
                        Rectangle()
                            .fill(Theme.separator)
                            .frame(height: 1)
                            .padding(.leading, rowPadding)
                    }
                }
            }
            .background(GlassPanel(radius: Theme.Radius.m))
        }
    }
}

/// A row inside `PanelList` that reacts to the pointer. The highlight is drawn
/// inside the shared plane, so the row does not come loose from the panel.
struct PanelRow<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var action: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    @State private var hovering = false

    var body: some View {
        let body = content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                    .fill(Theme.cardHover)
                    .opacity(hovering && !reduceMotion ? 0.85 : 0)
                    .padding(.horizontal, -Theme.Space.s)
                    .padding(.vertical, -Theme.Space.xs)
            )
            .animation(Theme.Motion.quick, value: hovering)
            .onHover { hovering = $0 && action != nil }

        if let action {
            Button(action: action) { body }
                .buttonStyle(.plain)
        } else {
            body
        }
    }
}

// MARK: - Components

struct Pill: View {
    var text: String
    var color: Color
    var symbol: String? = nil
    var filled: Bool = false
    /// A quiet pill — a reference label (stack, branch), not a status. No
    /// color or edge: in a row with four pills only one should be colored.
    var quiet: Bool = false
    /// Technology mark before the stack name.
    var stack: Ecosystem? = nil

    var body: some View {
        let tint = quiet ? Theme.textSecondary : color
        HStack(spacing: Theme.Space.xs) {
            if let stack, StackIcons.image(for: stack) != nil {
                StackIcon(ecosystem: stack, size: 11)
            }
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(Theme.Typo.caption.weight(quiet ? .medium : .semibold))
                // One line. Without this, long text wraps, the capsule
                // swells into an oval blob and breaks the row height.
                //
                // But not fixedSize: an incompressible label won space
                // from the item name, and in a narrow window the name was left as "..."
                // or as nothing at all. The label yields first.
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(filled ? color.onColor : tint)
        .padding(.horizontal, quiet ? Theme.Space.xs + 2 : Theme.Space.s)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(filled ? color : (quiet ? Theme.textTertiary.opacity(0.14) : color.opacity(0.13)))
        )
        .overlay(
            Capsule().strokeBorder(color.opacity(filled || quiet ? 0 : 0.22), lineWidth: 1)
        )
    }
}

/// The overview's main indicator: a thick gradient ring with a soft glow
/// around it. The glow is the same ring, blurred and laid underneath; without it
/// the ring looks like a blueprint, not a source of light.
struct ReclaimRing: View {
    var fraction: Double
    var title: String
    var caption: String
    var color: Color
    var size: CGFloat = 210

    /// Ring thickness grows with the diameter — the proportions hold
    /// both in the overview and in the compact menu bar panel.
    private var lineWidth: CGFloat { size * 0.105 }

    private var trim: Double { max(0.004, min(1, fraction)) }

    private var ringGradient: AngularGradient {
        AngularGradient(gradient: Gradient(colors: [Color.hex(0x0047FF), Color.hex(0x2F7BFF),
                                                    Color.hex(0x5A9BFF), Color.hex(0x0047FF)]),
                        center: .center)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.ringTrack, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: trim)
                .stroke(ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.7), value: fraction)

            VStack(spacing: 3) {
                Text(title)
                    .font(Theme.Typo.metric(size * 0.165))
                    .foregroundStyle(Theme.textPrimary)
                    .numeric()
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text(caption)
                    .font(.system(size: size * 0.057, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, size * 0.18)
        }
        .frame(width: size, height: size)
    }
}

/// A small glass drop with an icon — the section's identifying mark in
/// the sidebar, tiles and rows. The section color lives only in the icon's
/// glow; a selected drop's glass lightens and an icy rim lights up.
struct IconTile: View {
    var symbol: String
    var color: Color
    var size: CGFloat = 28
    var filled: Bool = false

    /// A flat tile: the selected section gets the logo's solid blue and
    /// a white symbol, the rest only a muted symbol.
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(filled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.05)))
            Image(systemName: symbol)
                .font(.system(size: size * 0.46, weight: .medium))
                .foregroundStyle(filled ? Color.white : Theme.textSecondary)
        }
        .frame(width: size, height: size)
    }
}

/// A horizontal bar made of several segments.
struct SegmentBar: View {
    struct Segment: Identifiable {
        let id = UUID()
        var value: Int64
        var color: Color
    }

    var segments: [Segment]
    var total: Int64
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1.5) {
                ForEach(segments) { segment in
                    let fraction = total > 0 ? Double(segment.value) / Double(total) : 0
                    Capsule()
                        .fill(segment.color)
                        .frame(width: max(fraction > 0 ? 3 : 0, geo.size.width * fraction))
                        // The bar travels to the new share: after a cleanup you can see
                        // what exactly moved, not only the final picture.
                        .animation(Theme.Motion.gentle, value: fraction)
                }
                Spacer(minLength: 0)
            }
            .frame(height: height)
            .background(Capsule().fill(Theme.stroke.opacity(0.7)))
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

struct StatTile: View {
    var title: String
    var value: String
    var caption: String
    var symbol: String
    var color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                IconTile(symbol: symbol, color: color, size: 30)
                Text(title)
                    .font(Theme.Typo.body.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(Theme.Typo.metric(26))
                .foregroundStyle(Theme.textPrimary)
                .numeric()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(caption)
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct SectionHeader: View {
    var title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.Typo.title)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer()
            if let trailing { trailing }
        }
    }
}

/// An action icon at the end of a row: show in Finder, delete, expand.
/// These used to be bare `Image`s at 10–11pt with no hit area — small
/// for both the eye and the pointer. A 15pt symbol in a 28×28 pad with a highlight.
struct RowIconButton: View {
    var symbol: String
    var tint: Color = Theme.textSecondary
    var help: String? = nil
    var rotated: Bool = false
    var enabled: Bool = true
    var action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(rotated ? 90 : 0))
                .animation(Theme.Motion.snappy, value: rotated)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.xs, style: .continuous)
                        .fill(Theme.cardHover)
                        .opacity(hovering && enabled ? 1 : 0)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .animation(Theme.Motion.quick, value: hovering)
        .onHover { hovering = $0 }
        .help(help ?? "")
    }
}

struct SelectBox: View {
    var isOn: Bool
    var enabled: Bool = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Color.clear))
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : Theme.textTertiary.opacity(0.55), lineWidth: 1.4)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 18, height: 18)
            // The hit area is wider than the square itself: hitting a 17pt target
            // with the mouse is awkward, and visually the checkbox has no room to grow.
            .padding(5)
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.35)
            .scaleEffect(pressed ? 0.86 : 1)
            .animation(Theme.Motion.snappy, value: isOn)
            .animation(Theme.Motion.quick, value: pressed)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in pressed = true }
                .onEnded { _ in pressed = false }
        )
    }

    @State private var pressed = false
}

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            // An icon in a glass circle: an empty state is part of the system too,
            // not a bare symbol in the middle of the screen.
            ZStack {
                Circle().fill(Color.white.opacity(0.08))
                Circle().fill(Theme.card)
                Circle().strokeBorder(Theme.stroke, lineWidth: 1)
                Image(systemName: symbol)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Theme.accentSoft)
            }
            .frame(width: 64, height: 64)
            .padding(.bottom, Theme.Space.xs)

            Text(title)
                .font(Theme.Typo.section)
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, Theme.Space.xs)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.Space.xxl)
    }
}

/// "There is data, but nothing matched the filter". The list used to
/// just draw zero rows in this case, leaving the screen empty — the person
/// saw a blank area and could not tell whether it was broken or meant to be.
struct NoMatchesView: View {
    var message: String
    var resetTitle: String = "Reset filters"
    var reset: () -> Void

    var body: some View {
        EmptyStateView(symbol: "line.3.horizontal.decrease.circle",
                       title: "Nothing matched",
                       message: message,
                       actionTitle: resetTitle,
                       action: reset)
    }
}

/// The round main-action button — liquid glass, like a voice recorder's
/// button: a transparent disc refracts what is beneath it (system
/// Liquid Glass on macOS 26+, a material on older versions), a bright
/// white highlight along the rim, a darker circle inside with a thin white rim, and an icon.
/// The caption hangs below the button and "flows" when it changes (`GooeyText`).
/// Progress is a white arc along the glass ring.
struct RoundActionButton: View {
    /// The "stop" icon: a white rounded square instead of an SF Symbol.
    static let stopGlyph = "__stop"

    var title: String
    var subtitle: String? = nil
    var symbol: String? = "magnifyingglass"
    var enabled: Bool = true
    /// 0…1 — progress arc (scan, cleanup); nil — no arc.
    var progress: Double? = nil
    var action: () -> Void

    @State private var hovering = false
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let size: CGFloat = 96

    private var jelly: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.45, dampingFraction: 0.55)
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                // A soft contact shadow under the glass.
                glass
            }
            .frame(width: size + 40, height: size + 40)
            .scaleEffect(pressed ? 0.92 : (hovering ? 1.04 : 1))
            .animation(jelly, value: pressed)
            .animation(jelly, value: hovering)
            .contentShape(Circle().inset(by: 20))
            .overlay(alignment: .bottom) {
                label.offset(y: subtitle == nil ? 16 : 30)
            }
        }
        .buttonStyle(PressReporting(pressed: $pressed))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .onHover { hovering = $0 && enabled }
        .accessibilityLabel(subtitle.map { "\(title), \($0)" } ?? title)
    }

    private var rim: LinearGradient {
        LinearGradient(stops: [.init(color: .white.opacity(0.95), location: 0),
                               .init(color: .white.opacity(0.25), location: 0.35),
                               .init(color: .white.opacity(0.10), location: 0.6),
                               .init(color: .white.opacity(0.70), location: 1)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var glass: some View {
        ZStack {
            // The glass disc.
            glassDisc
                .frame(width: size, height: size)

            // The progress arc along the glass ring.
            if let progress {
                Circle()
                    .trim(from: 0, to: max(0.005, min(1, progress)))
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size - 10, height: size - 10)
                    .animation(Theme.Motion.gentle, value: progress)
            }

            glyph
                .id(symbol)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
        }
        .animation(jelly, value: symbol)
    }

    /// A flat disc: the logo's solid blue, no glass or highlights.
    private var glassDisc: some View {
        Circle().fill(Theme.accent.opacity(pressed ? 0.8 : 1))
    }

    @ViewBuilder
    private var glyph: some View {
        if symbol == Self.stopGlyph {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(.white)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        } else if let symbol {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
        }
    }

    /// Caption under the button; a text change flows "viscously".
    private var label: some View {
        VStack(spacing: 0) {
            GooeyText(text: title, font: .system(size: 14, weight: .semibold))
            if let subtitle {
                GooeyText(text: subtitle, font: .system(size: 11.5, weight: .semibold),
                          color: .white.opacity(0.75))
                    .frame(height: 18)
            }
        }
        .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        .allowsHitTesting(false)
    }
}

/// A style with no decoration that reports the press outward — so the
/// "jelly" spring lives in the button itself, not in the style.
private struct PressReporting: ButtonStyle {
    @Binding var pressed: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, on in pressed = on }
    }
}

// MARK: - Buttons

/// A disabled button must look disabled.
///
/// `ButtonStyle` does not know about `.disabled(…)` by itself: the state lives in the environment.
/// Without this the "Commit" button looked clickable during conflicts
/// and silently did nothing.
private struct DisabledDimming: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .opacity(isEnabled ? 1 : 0.4)
            .saturation(isEnabled ? 1 : 0.35)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    /// `nil` — a white button with dark text, like "Remove" / "Done";
    /// a given color — a solid fill for actions with their own meaning
    /// (irreversible deletion, publishing).
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return configuration.label
            .font(Theme.Typo.row)
            // Our fills are light (white glass, ice), so the text is
            // dark; white text remains only on the red "delete".
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.m + 2)
            .padding(.vertical, 7)
            .background(
                shape.fill(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.accent))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .modifier(DisabledDimming())
    }
}

struct SoftButtonStyle: ButtonStyle {
    var tint: Color = Theme.textSecondary

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return configuration.label
            .font(Theme.Typo.body.weight(.semibold))
            .foregroundStyle(tint == Theme.textSecondary || tint == Theme.accent || tint == Theme.textPrimary ? Color.white.opacity(0.94) : tint)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, 7)
            .background(shape.fill(Color.white.opacity(configuration.isPressed ? 0.05 : 0.08)))
            .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .modifier(DisabledDimming())
    }
}
