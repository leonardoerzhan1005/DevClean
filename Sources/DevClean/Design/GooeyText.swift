import SwiftUI

/// A label that "flows" when its text changes: the old letters
/// blur and fade out, the new ones emerge from the blur, and a hard
/// alpha threshold on top fuses the overlapping blurred letters
/// into liquid drops — the same trick as blur + contrast on the web.
///
/// The transition lasts 0.5 s. A new change mid-transition restarts it
/// from the current frame; nothing piles up. With "Reduce motion"
/// — a plain change with no effect.
struct GooeyText: View {
    var text: String
    var font: Font = .system(size: 15, weight: .semibold)
    var color: Color = .white

    @State private var shown: String
    @State private var previous: String

    init(text: String, font: Font = .system(size: 15, weight: .semibold), color: Color = .white) {
        self.text = text
        self.font = font
        self.color = color
        _shown = State(initialValue: text)
        _previous = State(initialValue: text)
    }
    @State private var start: Date = .distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let duration: Double = 0.5

    var body: some View {
        Group {
            // Outside a transition — plain text. A frozen TimelineView was not
            // redrawn after the first frame, and a label that had never
            // changed stayed empty.
            if reduceMotion || !Theme.motionEnabled || Date().timeIntervalSince(start) > duration {
                Text(text).font(font).foregroundStyle(color)
                    .frame(width: 220, height: 28)
            } else {
                TimelineView(.animation) { ctx in
                    let p = min(1, max(0, ctx.date.timeIntervalSince(start) / duration))
                    canvas(progress: p)
                }
            }
        }
        .onChange(of: text) { old, new in
            // If a transition is still running, "old" becomes whichever is more
            // visible right now — the change is picked up without a jump.
            let p = Date().timeIntervalSince(start) / duration
            previous = p < 0.5 ? previous : shown
            shown = new
            start = Date()
            // When the transition ends, go back to plain text.
            let mark = start
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) {
                if start == mark { start = mark.addingTimeInterval(-0.001) }
            }
        }
        .accessibilityLabel(text)
    }

    private func canvas(progress p: Double) -> some View {
        // Smooth motion: slow at the start and at the end.
        let e = p * p * (3 - 2 * p)
        let settled = p >= 1
        return Canvas { ctx, size in
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            if settled {
                ctx.draw(ctx.resolve(Text(shown).font(font).foregroundColor(color)), at: mid)
                return
            }
            // The alpha threshold is the "contrast" that fuses the drops.
            ctx.addFilter(.alphaThreshold(min: 0.2, color: color))
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 8 * e))
                layer.opacity = min(1, (1 - e) * 1.5)
                layer.draw(layer.resolve(Text(previous).font(font).foregroundColor(color)), at: mid)
            }
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 8 * (1 - e)))
                layer.opacity = min(1, e * 1.5)
                layer.draw(layer.resolve(Text(shown).font(font).foregroundColor(color)), at: mid)
            }
        }
        .frame(width: 220, height: 28)
    }
}
