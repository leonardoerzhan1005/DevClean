import SwiftUI
import AppKit

/// A living haze under the glass: soft blobs of peach, magenta, violet and
/// light blue drift slowly and change shape, like in a lava lamp. Each
/// blob is a radial gradient (no blur filter: that keeps it cheap at 60 fps).
/// Without animation (snapshots, "Reduce motion") — a frozen frame.
struct LavaMist: View {
    var intensity: Double = 1
    var fps: Double = 60

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Blob {
        var color: UInt32
        var opacity: Double
        var radius: CGFloat   // fraction of the width
        var center: CGPoint   // fractions of the width/height
        var orbit: CGSize     // motion amplitude, fractions
        var speed: Double     // revolutions per minute
        var phase: Double
    }

    private let blobs: [Blob] = [
        .init(color: 0xDDE8F5, opacity: 0.38, radius: 0.30, center: .init(x: 0.22, y: 0.78),
              orbit: .init(width: 0.10, height: 0.08), speed: 2.2, phase: 0.0),
        .init(color: 0x7CD8FF, opacity: 0.42, radius: 0.34, center: .init(x: 0.70, y: 0.70),
              orbit: .init(width: 0.12, height: 0.10), speed: 1.7, phase: 1.3),
        .init(color: 0x4F6F98, opacity: 0.50, radius: 0.40, center: .init(x: 0.45, y: 0.35),
              orbit: .init(width: 0.14, height: 0.09), speed: 1.3, phase: 2.6),
        .init(color: 0x6FD0C8, opacity: 0.34, radius: 0.28, center: .init(x: 0.18, y: 0.25),
              orbit: .init(width: 0.09, height: 0.12), speed: 2.0, phase: 4.1),
        .init(color: 0x8AA8D8, opacity: 0.36, radius: 0.30, center: .init(x: 0.85, y: 0.22),
              orbit: .init(width: 0.08, height: 0.10), speed: 1.5, phase: 5.0),
    ]

    var body: some View {
        if reduceMotion || !Theme.motionEnabled {
            canvas(time: 0)
        } else {
            // Motion is handed to Core Animation: the layers drift in the render server,
            // and the app doesn't redraw frames itself. Through a SwiftUI timeline
            // the haze ate more than half a core.
            MistLayers(blobs: blobs.map { .init(color: $0.color, opacity: $0.opacity * intensity,
                                                 radius: $0.radius, center: $0.center, orbit: $0.orbit,
                                                 speed: $0.speed, phase: $0.phase) })
                .allowsHitTesting(false)
        }
    }

    private func canvas(time: Double) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                ForEach(Array(blobs.enumerated()), id: \.offset) { _, b in
                    let a = time / 60 * b.speed * 2 * .pi + b.phase
                    // Two frequencies along the axes — the path doesn't close into a circle, the blob "drifts".
                    let x = (b.center.x + b.orbit.width * cos(a)) * w
                    let y = (b.center.y + b.orbit.height * sin(a * 1.37)) * h
                    // The blob "breathes" and stretches slightly — it changes shape.
                    let r = b.radius * w * (1 + 0.12 * sin(a * 0.8 + 1))
                    let stretch = 1 + 0.18 * sin(a * 1.1)
                    Ellipse()
                        .fill(RadialGradient(colors: [Color.hex(b.color).opacity(b.opacity * intensity),
                                                      Color.hex(b.color).opacity(b.opacity * intensity * 0.35),
                                                      .clear],
                                             center: .center, startRadius: 0, endRadius: r))
                        .frame(width: r * 2 * stretch, height: r * 2 / stretch)
                        .position(x: x, y: y)
                        .blendMode(.screen)
                }
            }
            .frame(width: w, height: h)
        }
        .allowsHitTesting(false)
    }
}

/// Haze blobs as CAGradientLayers with endless position
/// and "breathing" animations. The layout is recalculated when the size changes.
private struct MistLayers: NSViewRepresentable {
    var blobs: [LavaMist.Blob]

    func makeNSView(context: Context) -> MistView {
        let view = MistView()
        view.blobs = blobs
        return view
    }

    func updateNSView(_ view: MistView, context: Context) {}

    final class MistView: NSView {
        var blobs: [LavaMist.Blob] = []
        private var laidOutSize: CGSize = .zero

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
        }
        required init?(coder: NSCoder) { fatalError() }

        override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            guard bounds.size != laidOutSize, bounds.width > 10 else { return }
            laidOutSize = bounds.size
            rebuild()
        }

        private func rebuild() {
            guard let root = layer else { return }
            root.sublayers?.forEach { $0.removeFromSuperlayer() }
            let w = bounds.width, h = bounds.height
            for b in blobs {
                let r = b.radius * w
                let g = CAGradientLayer()
                g.type = .radial
                let c = NSColor(Color.hex(b.color))
                g.colors = [c.withAlphaComponent(b.opacity).cgColor,
                            c.withAlphaComponent(b.opacity * 0.35).cgColor,
                            c.withAlphaComponent(0).cgColor]
                g.locations = [0, 0.5, 1]
                g.startPoint = CGPoint(x: 0.5, y: 0.5)
                g.endPoint = CGPoint(x: 1, y: 1)
                g.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)

                // The path is the same Lissajous figure as in the static frame.
                let period = 60 / b.speed
                let steps = 90
                var points: [NSValue] = []
                for i in 0...steps {
                    let a = Double(i) / Double(steps) * 2 * .pi + b.phase
                    points.append(NSValue(point: CGPoint(
                        x: (b.center.x + b.orbit.width * cos(a)) * w,
                        y: (b.center.y + b.orbit.height * sin(a * 1.37)) * h)))
                }
                g.position = points[0].pointValue
                let move = CAKeyframeAnimation(keyPath: "position")
                move.values = points
                move.duration = period
                move.repeatCount = .infinity
                move.calculationMode = .cubic
                g.add(move, forKey: "drift")

                // "Breathing": the blob stretches now lengthwise, now crosswise.
                let breathe = CABasicAnimation(keyPath: "transform")
                breathe.fromValue = CATransform3DMakeScale(1.15, 0.88, 1)
                breathe.toValue = CATransform3DMakeScale(0.9, 1.12, 1)
                breathe.duration = period / 3
                breathe.autoreverses = true
                breathe.repeatCount = .infinity
                breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                breathe.timeOffset = b.phase
                g.add(breathe, forKey: "breathe")

                root.addSublayer(g)
            }
        }
    }
}
