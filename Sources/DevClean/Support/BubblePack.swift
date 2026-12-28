import CoreGraphics
import Foundation

/// Dense circle packing: a circle's area is proportional to its size.
///
/// A greedy algorithm: the biggest goes in the center, each next one is placed
/// flush against one of those already placed, at the candidate point closest
/// to the center that overlaps nobody. For a dozen or two circles that is
/// more than enough, and the result is stable: the same data gives
/// the same picture.
enum BubblePack {
    struct Bubble<Item> {
        var item: Item
        var center: CGPoint
        var radius: CGFloat
    }

    /// - Parameters:
    ///   - minShare: the smallest circle's radius is at least this share of the
    ///     largest — otherwise a label won't fit on the small ones.
    ///   - gap: the gap between circles, in points of the final layout.
    static func layout<Item>(_ items: [Item], value: (Item) -> Double,
                             in rect: CGRect, minShare: CGFloat = 0.26,
                             exponent: Double = 0.5,
                             gap: CGFloat = 8) -> [Bubble<Item>] {
        guard !items.isEmpty, rect.width > 10, rect.height > 10 else { return [] }

        let values = items.map { max(0, value($0)) }
        let maxValue = max(values.max() ?? 1, 1)
        // The radius is the root of the value: the eye compares areas. An exponent
        // below 0.5 evens out the difference when one folder dwarfs the rest.
        let radii: [CGFloat] = values.map { v in
            max(minShare, CGFloat(pow(v / maxValue, exponent)))
        }

        // Packing in arbitrary units (largest radius = 1).
        let pad: CGFloat = 0.06
        var placed: [(CGPoint, CGFloat)] = []
        for r in radii {
            if placed.isEmpty {
                placed.append((.zero, r))
                continue
            }
            var best: CGPoint? = nil
            var bestDistance = CGFloat.greatestFiniteMagnitude
            for (c, pr) in placed {
                let d = pr + r + pad
                for step in 0..<36 {
                    let a = CGFloat(step) * .pi / 18
                    // A slight horizontal stretch: the window is wider than it is tall.
                    let p = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                    let fits = placed.allSatisfy { other in
                        hypot(p.x - other.0.x, p.y - other.0.y) >= other.1 + r + pad - 0.0001
                    }
                    guard fits else { continue }
                    let dist = hypot(p.x * 0.8, p.y * 1.15)
                    if dist < bestDistance {
                        bestDistance = dist
                        best = p
                    }
                }
            }
            placed.append((best ?? CGPoint(x: CGFloat(placed.count) * 2, y: 0), r))
        }

        // Fit into the rectangle.
        let minX = placed.map { $0.0.x - $0.1 }.min() ?? 0
        let maxX = placed.map { $0.0.x + $0.1 }.max() ?? 0
        let minY = placed.map { $0.0.y - $0.1 }.min() ?? 0
        let maxY = placed.map { $0.0.y + $0.1 }.max() ?? 0
        let w = max(0.001, maxX - minX)
        let h = max(0.001, maxY - minY)
        let scale = min(rect.width / w, rect.height / h) * 0.96
        let offset = CGPoint(x: rect.midX - (minX + w / 2) * scale,
                             y: rect.midY - (minY + h / 2) * scale)

        return zip(items, placed).map { item, p in
            Bubble(item: item,
                   center: CGPoint(x: p.0.x * scale + offset.x, y: p.0.y * scale + offset.y),
                   radius: max(4, p.1 * scale - gap / 2))
        }
    }
}
