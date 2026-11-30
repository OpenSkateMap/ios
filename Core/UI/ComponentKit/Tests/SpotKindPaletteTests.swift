import SpotModelKit
import Testing
import UIKit
@testable import ComponentKit

@Suite(.timeLimit(.minutes(1)))
struct SpotKindPaletteTests {

    /// WCAG 2's relative luminance of an sRGB colour.
    private static func luminance(_ color: UIColor) -> Double {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let linear = [red, green, blue].map { channel -> Double in
            let value = Double(channel)
            return value <= 0.040_45 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    }

    @Test(arguments: SpotKind.allCases, [false, true])
    func `every glyph is at least 3:1 on its tile, the minimum for a graphic`(kind: SpotKind, isDark: Bool) {
        let palette = kind.palette(isDark: isDark)
        let values = [Self.luminance(palette.tile), Self.luminance(palette.glyph)].sorted(by: >)
        #expect((values[0] + 0.05) / (values[1] + 0.05) >= 3)
    }
}
