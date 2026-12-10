import UIKit

extension UICellAccessory {
    /// ↗ on a row that leaves the app: a web page, the Settings app, the App Store.
    static func opensElsewhere() -> UICellAccessory {
        let arrow = UIImageView(image: UIImage(systemName: "arrow.up.forward"))
        arrow.tintColor = .tertiaryLabel
        arrow.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        // INVARIANT: Nearest the edge, so a value label sits before it.
        return .customView(configuration: .init(customView: arrow, placement: .trailing(at: { $0.count })))
    }
}

extension UICellAccessory {
    /// A small red dot on a row whose setting can't work as chosen; the row's VoiceOver value says why.
    static func attentionDot() -> UICellAccessory {
        let dot = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        dot.backgroundColor = .systemRed
        dot.layer.cornerRadius = 4
        dot.isAccessibilityElement = false
        return .customView(configuration: .init(customView: dot, placement: .trailing(), reservedLayoutWidth: .actual))
    }
}
