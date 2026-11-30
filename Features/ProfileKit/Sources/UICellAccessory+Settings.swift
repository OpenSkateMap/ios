import UIKit

extension UICellAccessory {
    /// ↗ on a row that leaves the app: a web page, the Settings app, the App Store.
    static func opensElsewhere() -> UICellAccessory {
        let arrow = UIImageView(image: UIImage(systemName: "arrow.up.forward"))
        arrow.tintColor = .tertiaryLabel
        arrow.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
            .applying(UIImage.SymbolConfiguration(weight: .semibold))
        // Nearest the edge, so a value label sits before it.
        return .customView(configuration: .init(customView: arrow, placement: .trailing(at: { $0.count })))
    }
}
