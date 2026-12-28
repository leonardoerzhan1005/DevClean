import CoreGraphics

/// Squarified treemap: the very algorithm that keeps tiles close
/// to squares rather than long strips — otherwise the map is unusable.
enum Treemap {

    struct Tile<Item> {
        var item: Item
        var rect: CGRect
    }

    static func layout<Item>(_ items: [Item],
                             value: (Item) -> Int64,
                             in bounds: CGRect) -> [Tile<Item>] {
        let values = items.map { max(0, Double(value($0))) }
        let total = values.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return [] }

        let area = Double(bounds.width) * Double(bounds.height)
        let scaled = values.map { $0 / total * area }

        var tiles: [Tile<Item>] = []
        var remaining = bounds
        var index = 0

        while index < scaled.count {
            let shortSide = Double(min(remaining.width, remaining.height))
            guard shortSide > 0.5 else { break }

            var row: [Double] = []
            var cursor = index
            var bestRatio = Double.infinity

            while cursor < scaled.count {
                let candidate = row + [scaled[cursor]]
                let ratio = worstAspectRatio(candidate, side: shortSide)
                if !row.isEmpty && ratio > bestRatio { break }
                bestRatio = ratio
                row = candidate
                cursor += 1
            }

            let rowSum = row.reduce(0, +)
            guard rowSum > 0 else { break }
            let thickness = rowSum / shortSide

            if remaining.width >= remaining.height {
                var y = Double(remaining.minY)
                for (offset, value) in row.enumerated() {
                    let height = value / thickness
                    tiles.append(Tile(item: items[index + offset],
                                      rect: CGRect(x: Double(remaining.minX), y: y,
                                                   width: thickness, height: height)))
                    y += height
                }
                remaining = CGRect(x: Double(remaining.minX) + thickness,
                                   y: Double(remaining.minY),
                                   width: Double(remaining.width) - thickness,
                                   height: Double(remaining.height))
            } else {
                var x = Double(remaining.minX)
                for (offset, value) in row.enumerated() {
                    let width = value / thickness
                    tiles.append(Tile(item: items[index + offset],
                                      rect: CGRect(x: x, y: Double(remaining.minY),
                                                   width: width, height: thickness)))
                    x += width
                }
                remaining = CGRect(x: Double(remaining.minX),
                                   y: Double(remaining.minY) + thickness,
                                   width: Double(remaining.width),
                                   height: Double(remaining.height) - thickness)
            }
            index += row.count
        }

        return tiles
    }

    /// How "stretched" the worst tile in a row is. One is a perfect square.
    static func worstAspectRatio(_ row: [Double], side: Double) -> Double {
        guard let maxValue = row.max(), let minValue = row.min(),
              minValue > 0, side > 0 else { return .infinity }
        let sum = row.reduce(0, +)
        guard sum > 0 else { return .infinity }
        let sumSquared = sum * sum
        let sideSquared = side * side
        return max(sideSquared * maxValue / sumSquared, sumSquared / (sideSquared * minValue))
    }
}
