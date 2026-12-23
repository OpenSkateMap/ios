public import UIKit

extension UIButton.Configuration {
    public static func primaryCapsule(title: String) -> UIButton.Configuration {
        var configuration = capsule(title: title)
        configuration.baseBackgroundColor = .label
        configuration.baseForegroundColor = .inverseLabel
        return configuration
    }

    public static func secondaryCapsule(title: String) -> UIButton.Configuration {
        var configuration = capsule(title: title)
        configuration.baseBackgroundColor = .tertiarySystemFill
        configuration.baseForegroundColor = .label
        return configuration
    }

    /// The capsule on glass: the quieter answer beside a primary one over a photo or a map.
    public static func glassCapsule(title: String) -> UIButton.Configuration {
        var configuration = capsule(title: title, base: .glass())
        configuration.baseForegroundColor = .label
        return configuration
    }

    private static func capsule(title: String, base: UIButton.Configuration = .filled()) -> UIButton.Configuration {
        var configuration = base
        configuration.title = title
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 15, leading: 24, bottom: 15, trailing: 24)
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: .current)
            attributes.merge(AttributeContainer([.paragraphStyle: centered]))
            return attributes
        }
        return configuration
    }
}

extension UIButton {
    public func capsuleHeight(fitting width: CGFloat) -> CGFloat {
        max(52, ceil(sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }
}
