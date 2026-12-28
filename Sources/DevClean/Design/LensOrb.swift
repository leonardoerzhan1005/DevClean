import SwiftUI

/// The disk map icon: a thick glass "cushion" in purple,
/// with a raised lens ring and a small dot handle on it. Drawn
/// with shapes, no images: the thickness is a stack of offset layers, the glass is
/// gradients and highlights.
struct LensOrb: View {
    var size: CGFloat = 200
    /// 0 — viewed straight on, 1 — a noticeable "on the table" tilt.
    var tilt: Double = 0.6

    private let violet = Color.hex(0x0047FF)
    private let deep = Color.hex(0x10161E)
    private let light = Color.hex(0xA9B4FF)

    var body: some View {
        let s = size
        let shape = RoundedRectangle(cornerRadius: s * 0.30, style: .continuous)
        let depth = s * 0.13

        ZStack {
            // Thickness: dark layers under the front face.
            ForEach(0..<10, id: \.self) { i in
                let t = Double(i) / 9
                shape
                    .fill(violet.blend(with: deep, by: 0.45 + 0.4 * t).opacity(0.95))
                    .offset(y: depth * (1 - t) * 0.0 + depth * CGFloat(9 - i) / 9)
            }
            // A light edge at the base — the glass lets light through.
            shape
                .strokeBorder(light.opacity(0.35), lineWidth: s * 0.012)
                .offset(y: depth)
                .blur(radius: s * 0.01)

            // Front face: translucent glass.
            shape
                .fill(LinearGradient(colors: [Color.hex(0x7F8AFA), violet, Color.hex(0x1F3F90)],
                                     startPoint: .top, endPoint: .bottom))
            shape
                .fill(RadialGradient(colors: [light.opacity(0.55), .clear],
                                     center: UnitPoint(x: 0.5, y: 0.45),
                                     startRadius: 0, endRadius: s * 0.5))
            // Highlight on top.
            Ellipse()
                .fill(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: s * 0.62, height: s * 0.20)
                .offset(y: -s * 0.33)
                .blur(radius: s * 0.015)
            // Glass edge: light at the top, fading toward the bottom.
            shape
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.75), light.opacity(0.25), .white.opacity(0.15)],
                                             startPoint: .top, endPoint: .bottom),
                              lineWidth: s * 0.018)

            glyph(s)
        }
        .frame(width: s, height: s)
        .padding(.bottom, depth)
        .rotation3DEffect(.degrees(28 * tilt), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
        .shadow(color: violet.opacity(0.55), radius: s * 0.16, y: s * 0.06)
    }

    /// The lens ring and the dot handle, embossed from the glass.
    private func glyph(_ s: CGFloat) -> some View {
        let ring = s * 0.40
        let width = s * 0.10
        let dot = s * 0.11
        let face = LinearGradient(colors: [.white, light], startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            // Shadow of the embossed ring on the glass.
            Circle().strokeBorder(deep.opacity(0.55), lineWidth: width)
                .frame(width: ring, height: ring)
                .offset(y: s * 0.025)
                .blur(radius: s * 0.012)
            // Side of the ring.
            Circle().strokeBorder(light.blend(with: violet, by: 0.45), lineWidth: width)
                .frame(width: ring, height: ring)
                .offset(y: s * 0.014)
            Circle().strokeBorder(face, lineWidth: width)
                .frame(width: ring, height: ring)
            // Highlight along the top of the ring.
            Circle().trim(from: 0.55, to: 0.85)
                .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: width * 0.22, lineCap: .round))
                .frame(width: ring - width * 0.9, height: ring - width * 0.9)
                .blur(radius: s * 0.004)

            // Handle: a dot below and to the right of the ring.
            let off = ring * 0.5 + dot * 0.55
            Circle().fill(deep.opacity(0.55)).frame(width: dot, height: dot)
                .offset(x: off * 0.72, y: off * 0.72 + s * 0.025).blur(radius: s * 0.01)
            Circle().fill(light.blend(with: violet, by: 0.45)).frame(width: dot, height: dot)
                .offset(x: off * 0.72, y: off * 0.72 + s * 0.012)
            Circle().fill(face).frame(width: dot, height: dot)
                .offset(x: off * 0.72, y: off * 0.72)
        }
        .offset(x: -s * 0.03, y: -s * 0.03)
    }
}
