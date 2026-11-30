public import SpotModelKit
public import UIKit

extension SpotKind {
    public var title: String {
        switch self {
        case .street: ComponentKitStrings.SpotKind.street
        case .park: ComponentKitStrings.SpotKind.park
        case .diy: ComponentKitStrings.SpotKind.diy
        case .plaza: ComponentKitStrings.SpotKind.plaza
        }
    }

    public var symbolName: String {
        switch self {
        case .street: "road.lanes"
        case .park: "figure.skateboarding"
        case .diy: "hammer.fill"
        case .plaza: "building.columns.fill"
        }
    }

    /// The tile of a spot without a photo (`SpotArtView`), in each appearance: what stands in while a photo loads.
    public nonisolated var tint: UIColor {
        UIColor { traits in self.palette(isDark: traits.userInterfaceStyle == .dark).tile }
    }

    /// The kind's symbol on its `tint`.
    public nonisolated var glyphColor: UIColor {
        UIColor { traits in self.palette(isDark: traits.userInterfaceStyle == .dark).glyph }
    }

    /// Kinds keep apart in lightness too, for greyscale and colour blindness; every glyph is at least 3:1 on its tile.
    nonisolated func palette(isDark: Bool) -> (tile: UIColor, glyph: UIColor) {
        switch (self, isDark) {
        case (.street, false): (.brand, UIColor(hex: 0x16130F))
        case (.street, true): (UIColor(hex: 0xD94A0B), UIColor(hex: 0x120F0C))
        case (.plaza, false): (UIColor(hex: 0xE7E1D6), UIColor(hex: 0x16130F))
        case (.plaza, true): (UIColor(hex: 0x3A3631), UIColor(hex: 0xE7E1D6))
        case (.park, false): (UIColor(hex: 0x6B797D), UIColor(hex: 0xF1EDE5))
        case (.park, true): (UIColor(hex: 0x3E494B), UIColor(hex: 0xE7E1D6))
        case (.diy, false): (UIColor(hex: 0x23201C), .brand)
        case (.diy, true): (UIColor(hex: 0x171513), .brand)
        }
    }
}

extension UIColor {
    fileprivate nonisolated convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1,
        )
    }
}
