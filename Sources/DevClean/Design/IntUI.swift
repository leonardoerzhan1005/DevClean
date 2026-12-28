import SwiftUI
import AppKit

/// The JetBrains Int UI palette ("New UI" from IntelliJ IDEA and PyCharm).
///
/// The values are carried over verbatim from the platform themes:
/// `platform/platform-resources/src/themes/expUI/expUI_light.theme.json`
/// and `expUI_dark.theme.json` of the JetBrains/intellij-community repository
/// (Apache License 2.0). Numbers only — no icons, no logos and
/// no JetBrains name are carried into the product: Apache 2.0 grants no
/// trademark rights (§6).
///
/// The two themes are two **different** ramps, not one inverted: the light one
/// has eleven green steps, the dark one twelve, and the same number
/// means different things in them. So the "light/dark" pair is given explicitly in
/// every semantic token below rather than computed by index.
enum IntUI {

    // MARK: - Raw ramps

    /// Light theme. `gray(1)` is the darkest end, `gray(14)` is white.
    enum Light {
        static let grayRamp: [UInt32] = [
            0x000000, 0x27282E, 0x383A42, 0x494B57, 0x5A5D6B, 0x6C707E, 0x818594,
            0xA8ADBD, 0xC9CCD6, 0xD3D5DB, 0xDFE1E5, 0xEBECF0, 0xF7F8FA, 0xFFFFFF
        ]
        static let blueRamp: [UInt32] = [
            0x2E55A3, 0x315FBD, 0x3369D6, 0x3574F0, 0x4682FA, 0x588CF3, 0x709CF5,
            0x88ADF7, 0xA0BDF8, 0xC2D6FC, 0xD4E2FF, 0xEDF3FF, 0xF5F8FE
        ]
        static let greenRamp: [UInt32] = [
            0x1E6B33, 0x1F7536, 0x1F8039, 0x208A3C, 0x369650, 0x55A76A,
            0x89C398, 0xAFDBB8, 0xC5E5CC, 0xE3F7E7, 0xF2FCF3
        ]
        static let yellowRamp: [UInt32] = [
            0xA46704, 0xC27D04, 0xDF9303, 0xFFAF0F, 0xFDBD3D,
            0xFED277, 0xFEE6B1, 0xFFF1D1, 0xFFF5DB, 0xFFFAEB
        ]
        static let redRamp: [UInt32] = [
            0xAD2B38, 0xBC303E, 0xCC3645, 0xDB3B4B, 0xE55765, 0xE46A76,
            0xED99A1, 0xF2B6BB, 0xFAD4D8, 0xFFEBEC, 0xFFF2F3, 0xFFF7F7
        ]
        static let orangeRamp: [UInt32] = [
            0xA14916, 0xB85516, 0xCE6117, 0xE56D17, 0xEC8F4C,
            0xF2B181, 0xF9D2B6, 0xFFEFE3, 0xFFF4EB
        ]
        static let tealRamp: [UInt32] = [
            0x096A6E, 0x077A7F, 0x058B90, 0x039BA1, 0x3FB3B8,
            0x7BCCCF, 0xB6E4E5, 0xDAF4F5, 0xF2FCFC
        ]
        static let purpleRamp: [UInt32] = [
            0x55339C, 0x643CB8, 0x7444D4, 0x834DF0, 0xA177F4,
            0xBFA1F8, 0xDCCBFB, 0xEFE5FF, 0xF5EDFF, 0xFAF5FF
        ]
    }

    /// Dark theme. `gray(1)` is the near-black editor background, `gray(14)` is white.
    enum Dark {
        static let grayRamp: [UInt32] = [
            0x1E1F22, 0x2B2D30, 0x393B40, 0x43454A, 0x4E5157, 0x5A5D63, 0x6F737A,
            0x868A91, 0x9DA0A8, 0xB4B8BF, 0xCED0D6, 0xDFE1E5, 0xF0F1F2, 0xFFFFFF
        ]
        static let blueRamp: [UInt32] = [
            0x25324D, 0x2E436E, 0x35538F, 0x375FAD, 0x366ACE, 0x3574F0, 0x467FF2,
            0x548AF7, 0x6B9BFA, 0x83ACFC, 0x99BBFF, 0xB5CEFF, 0xD1E0FF
        ]
        static let greenRamp: [UInt32] = [
            0x253627, 0x273828, 0x375239, 0x436946, 0x4E8052, 0x57965C,
            0x5FAD65, 0x73BD79, 0x89CC8E, 0xA0DBA5, 0xB9EBBD, 0xD4FAD7
        ]
        static let yellowRamp: [UInt32] = [
            0x3D3223, 0x5E4D33, 0x826A41, 0x9E814A, 0xBA9752, 0xD6AE58,
            0xF2C55C, 0xF5D273, 0xF7DE8B, 0xFCEBA4, 0xFFF6BD
        ]
        static let redRamp: [UInt32] = [
            0x402929, 0x472B2B, 0x5E3838, 0x7A4343, 0x9C4E4E, 0xBD5757,
            0xDB5C5C, 0xE37774, 0xEB938D, 0xF2B1AA, 0xF7CCC6, 0xFAE3DE
        ]
        static let orangeRamp: [UInt32] = [
            0x45322B, 0x614438, 0x825845, 0xA36B4E, 0xC27A53, 0xE08855,
            0xE5986C, 0xF0AC81, 0xF5BD98, 0xFACEAF, 0xFFDFC7
        ]
        static let tealRamp: [UInt32] = [
            0x1D3838, 0x1D3D3B, 0x1E4D4A, 0x20635D, 0x21786F, 0x238E82,
            0x24A394, 0x42B1A4, 0x60C0B5, 0x7DCEC5, 0x9BDDD6, 0xB9EBE6
        ]
        static let purpleRamp: [UInt32] = [
            0x2F2936, 0x3B3147, 0x433358, 0x583D7A, 0x6C469C, 0x8150BE,
            0x955AE0, 0xA571E6, 0xB589EC, 0xC4A0F3, 0xD4B8F9, 0xE4CEFF
        ]
    }

    /// A ramp step by its number from the JetBrains theme (`Gray1`, `Blue4`, …),
    /// that is, starting at one. Going past the edge is a token build error, not a silent
    /// black: the ramps are short and of different lengths, and a miss should be seen.
    private static func step(_ ramp: [UInt32], _ n: Int) -> NSColor {
        precondition(n >= 1 && n <= ramp.count, "Int UI: step \(n) is outside the ramp of \(ramp.count)")
        let v = ramp[n - 1]
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                       green: CGFloat((v >> 8) & 0xFF) / 255,
                       blue: CGFloat(v & 0xFF) / 255,
                       alpha: 1)
    }

    /// A "step in the light theme / step in the dark one" pair. The numbers always differ —
    /// that is the translation between the two ramps.
    private static func pair(_ ramp: KeyPath<Ramps, [UInt32]>, light l: Int, dark d: Int,
                             alpha: Double = 1) -> Color {
        let lc = step(Ramps.light[keyPath: ramp], l).withAlphaComponent(alpha)
        let dc = step(Ramps.dark[keyPath: ramp], d).withAlphaComponent(alpha)
        return .dynamic(light: lc, dark: dc)
    }

    private struct Ramps {
        let grayRamp, blueRamp, greenRamp, yellowRamp: [UInt32]
        let redRamp, orangeRamp, tealRamp, purpleRamp: [UInt32]
        static let light = Ramps(grayRamp: Light.grayRamp, blueRamp: Light.blueRamp,
                                 greenRamp: Light.greenRamp, yellowRamp: Light.yellowRamp,
                                 redRamp: Light.redRamp, orangeRamp: Light.orangeRamp,
                                 tealRamp: Light.tealRamp, purpleRamp: Light.purpleRamp)
        static let dark = Ramps(grayRamp: Dark.grayRamp, blueRamp: Dark.blueRamp,
                                greenRamp: Dark.greenRamp, yellowRamp: Dark.yellowRamp,
                                redRamp: Dark.redRamp, orangeRamp: Dark.orangeRamp,
                                tealRamp: Dark.tealRamp, purpleRamp: Dark.purpleRamp)
    }

    static func gray(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.grayRamp, light: light, dark: dark, alpha: alpha)
    }
    static func blue(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.blueRamp, light: light, dark: dark, alpha: alpha)
    }
    static func green(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.greenRamp, light: light, dark: dark, alpha: alpha)
    }
    static func yellow(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.yellowRamp, light: light, dark: dark, alpha: alpha)
    }
    static func red(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.redRamp, light: light, dark: dark, alpha: alpha)
    }
    static func orange(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.orangeRamp, light: light, dark: dark, alpha: alpha)
    }
    static func teal(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.tealRamp, light: light, dark: dark, alpha: alpha)
    }
    static func purple(light: Int, dark: Int, alpha: Double = 1) -> Color {
        pair(\.purpleRamp, light: light, dark: dark, alpha: alpha)
    }

    // MARK: - Roles
    //
    // What follows is not an invention but the `ui` section carried over from the same two files:
    // the theme key is given in a comment so that a divergence is visible at
    // the next palette update.

    /// Window background. Theme: `ToolWindow.background` — Gray13 / editor Gray1.
    /// The dark theme takes the editor background, not the panels': a card has to be
    /// lighter than the canvas, otherwise the "raised" surface sinks.
    /// A purple theme in the spirit of the big cleaners: a dark window with a gradient,
    /// surfaces are translucent white glass over it. The colors are fixed:
    /// the app is always in the dark appearance.
    private static func fixed(_ v: UInt32, _ a: Double = 1) -> Color { Color.hex(v, alpha: a) }

    static let windowBackground = fixed(0x0E1014)

    /// Card surface — white glass.
    static let surface = Color.hex(0x171A20)
    static let surfaceHover = Color.hex(0x1D2128)

    static let border = Color.white.opacity(0.07)
    static let borderSubtle = Color.white.opacity(0.05)

    static let text = Color.white
    static let textSecondary = Color.white.opacity(0.74)
    static let textDisabled = Color.white.opacity(0.48)
    static let textOnAccent = Color.white

    /// Accent — magenta, like the primary action button.
    static let accent = fixed(0x2F7BFF)
    static let accentPressed = fixed(0x1F5FE0)
    static let accentText = fixed(0x8DB6FF)
    static let selection = fixed(0x2F7BFF, 0.22)

    /// Statuses. Taken from `Label.errorForeground` / `warningForeground`
    /// and `VersionControl.GitLog.localBranchIconColor`, that is exactly the
    /// colors the IDE paints the same entities with.
    static let success = green(light: 5, dark: 7)
    static let warning = yellow(light: 4, dark: 7)
    static let warningText = yellow(light: 1, dark: 5)
    static let danger = red(light: 4, dark: 7)

    /// Extra tones for categories and sections.
    static let violet = purple(light: 4, dark: 9)
    static let cyan = teal(light: 4, dark: 7)
    static let amber = orange(light: 4, dark: 7)

    /// Colors of git entities — `VersionControl.GitLog.*`. These are what IDEA
    /// labels branches with in the log, and on the commit graph they read as
    /// a familiar vocabulary rather than arbitrary coloring.
    enum Git {
        static let head = yellow(light: 4, dark: 8)
        static let localBranch = green(light: 5, dark: 7)
        static let remoteBranch = purple(light: 4, dark: 9)
        static let tag = gray(light: 6, dark: 8)
        static let other = gray(light: 6, dark: 8)
        /// Highlight of the current branch row. `Log.Commit.currentBranchBackground`.
        static let currentBranchRow = Color.dynamic(
            light: NSColor(srgbRed: 0xED / 255, green: 0xF3 / 255, blue: 0xFF / 255, alpha: 1),
            dark: NSColor(srgbRed: 0x28 / 255, green: 0x30 / 255, blue: 0x44 / 255, alpha: 1))
    }
}
