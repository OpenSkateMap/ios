public import UIKit

extension UIFont {
    /// `.current` is the traits UIKit is resolving for (a button's title transformer runs with its own).
    public static func preferredFont(forTextStyle style: TextStyle,
                                     weight: Weight,
                                     design: UIFontDescriptor.SystemDesign = .default,
                                     compatibleWith traits: UITraitCollection = .current) -> UIFont {
        let defaultSize = UIFontDescriptor
            .preferredFontDescriptor(
                withTextStyle: style,
                compatibleWith: UITraitCollection(preferredContentSizeCategory: .large),
            )
            .pointSize
        let system = UIFont.systemFont(ofSize: defaultSize, weight: weight)
        let base = system.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: defaultSize) } ?? system
        return UIFontMetrics(forTextStyle: style).scaledFont(
            for: base,
            compatibleWith: traits,
        )
    }
}
