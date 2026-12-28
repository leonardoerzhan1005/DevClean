import SwiftUI
import AppKit

/// The shape of a dimensional icon. Each is its section's own "stamp tile".
enum OrbShape {
    case disc, octagon, hexagon, chevron, squircle, blob

    var shape: AnyShape {
        switch self {
        case .disc:     return AnyShape(Circle())
        case .octagon:  return AnyShape(RoundedPolygon.regular(sides: 8, rotation: .pi / 8, corner: 0.07))
        case .hexagon:  return AnyShape(RoundedPolygon.regular(sides: 6, rotation: 0, corner: 0.09))
        case .chevron:  return AnyShape(RoundedPolygon(points: [
                                CGPoint(x: 0.10, y: 0.10), CGPoint(x: 0.90, y: 0.10),
                                CGPoint(x: 0.90, y: 0.92), CGPoint(x: 0.50, y: 0.66),
                                CGPoint(x: 0.10, y: 0.92)], corner: 0.12))
        case .squircle: return AnyShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        // Four soft bulges — a "cloud" or a "cushion".
        case .blob:     return AnyShape(RoundedPolygon(points: (0..<8).map { i -> CGPoint in
                                let a = Double(i) * .pi / 4 - .pi / 4
                                let r = i % 2 == 0 ? 0.52 : 0.30
                                return CGPoint(x: 0.5 + r * cos(a), y: 0.5 + r * sin(a))
                            }, corner: 0.20))
        }
    }
}

/// A polygon with rounded corners. Points are in fractions of the frame,
/// `corner` is the rounding radius in fractions of the shorter side.
struct RoundedPolygon: Shape {
    var points: [CGPoint]
    var corner: CGFloat

    static func regular(sides: Int, rotation: Double, corner: CGFloat) -> RoundedPolygon {
        let pts = (0..<sides).map { i -> CGPoint in
            let a = rotation + Double(i) * 2 * .pi / Double(sides) - .pi / 2
            return CGPoint(x: 0.5 + 0.5 * cos(a), y: 0.5 + 0.5 * sin(a))
        }
        return RoundedPolygon(points: pts, corner: corner)
    }

    func path(in rect: CGRect) -> Path {
        let p = points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
        let r = corner * min(rect.width, rect.height)
        var path = Path()
        guard p.count > 2 else { return path }
        func towards(_ a: CGPoint, _ b: CGPoint, _ d: CGFloat) -> CGPoint {
            let dx = b.x - a.x, dy = b.y - a.y
            let len = max(0.001, sqrt(dx * dx + dy * dy))
            let t = min(d, len / 2) / len
            return CGPoint(x: a.x + dx * t, y: a.y + dy * t)
        }
        for i in 0..<p.count {
            let prev = p[(i - 1 + p.count) % p.count]
            let cur = p[i]
            let next = p[(i + 1) % p.count]
            let start = towards(cur, prev, r)
            let end = towards(cur, next, r)
            if i == 0 { path.move(to: start) } else { path.addLine(to: start) }
            path.addQuadCurve(to: end, control: cur)
        }
        path.closeSubpath()
        return path
    }
}

/// A section mark (formerly a glass drop), the same material as the primary
/// button: a transparent disc with a white rim, inside it a darker circle with
/// its own thin rim and a white symbol. The section color doesn't fill the mark,
/// it only lights it from below, as if light had passed through the glass.
/// `shape` and `tilt` are kept for the sake of old call sites: the drop is always round
/// and lies flat — that is the app's signature.
struct Orb3D: View {
    var symbol: String
    var color: Color
    var shape: OrbShape = .squircle
    var size: CGFloat = 96
    var tilt: Double = 1

    /// A calm flat mark: a rounded square one step lighter than
    /// the card and a symbol in the section color. No highlights, shadows or glow —
    /// the mark names the section and doesn't draw the eye.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        ZStack {
            shape.fill(color.opacity(0.12))
            shape.strokeBorder(color.opacity(0.22), lineWidth: max(1, size * 0.01))
            Image(systemName: symbol)
                .font(.system(size: size * 0.40, weight: .medium))
                .foregroundStyle(color)
        }
        .frame(width: size, height: size)
    }
}

private extension AnyShape {
    /// Only `InsettableShape` has `strokeBorder`; for an arbitrary
    /// shape we draw a regular stroke clipped by the shape itself.
    func strokeBorderCompat<S: ShapeStyle>(_ style: S, lineWidth: CGFloat) -> some View {
        self.stroke(style, lineWidth: lineWidth * 2).clipShape(self)
    }
}

extension Color {
    /// A mix of two colors: `Color.mix` exists only from macOS 15, and the target is 14.
    func blend(with other: Color, by amount: Double) -> Color {
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .white
        let b = NSColor(other).usingColorSpace(.sRGB) ?? .white
        return Color(nsColor: a.blended(withFraction: CGFloat(amount), of: b) ?? a)
    }
}
