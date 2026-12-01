public import UIKit

extension UIColor {
    /// The website's accent, #F5520A, the same in light and dark. Black type on it keeps small text above 4.5:1.
    public nonisolated static let brand = UIColor(hex: 0xF5520A)

    /// An opaque sRGB colour written as `0xRRGGBB`.
    public nonisolated convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1,
        )
    }
}
