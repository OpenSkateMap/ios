import PinLayout
public import SpotModelKit
public import UIKit

// MARK: - SpotArtView

/// What a spot without a photo shows: its kind's symbol on a flat tile in the kind's colours (`SpotKind.tint`,
/// `glyphColor`). Put it inside the view a photo would fill, so it takes that view's corners, and hide it once there's
/// a photo.
public final class SpotArtView: UIView {

    // MARK: Properties

    private let glyphView = UIImageView()
    private var pointSize: CGFloat = 0

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        super.init(frame: frame)

        isUserInteractionEnabled = false
        isAccessibilityElement = false
        glyphView.contentMode = .center
        addSubview(glyphView)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        glyphView.pin
            .all()
        let wanted = Self.pointSize(for: bounds.size)
        if wanted != pointSize {
            pointSize = wanted
            glyphView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: wanted, weight: .semibold)
        }
    }

    // MARK: Static Functions

    /// The tile at `size` in both appearances, for a content configuration that picks one itself.
    public static func image(_ kind: SpotKind, size: CGSize, scale: CGFloat) -> UIImage {
        let scale = scale > 0 ? scale : 3
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection { traits in
                traits.userInterfaceStyle = style
                traits.displayScale = scale
            }
            let format = UIGraphicsImageRendererFormat(for: traits)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                kind.tint.resolvedColor(with: traits).setFill()
                UIRectFill(CGRect(origin: .zero, size: size))
                let configuration = UIImage.SymbolConfiguration(pointSize: pointSize(for: size), weight: .semibold)
                guard let glyph = UIImage(systemName: kind.symbolName, withConfiguration: configuration)?
                    .withTintColor(kind.glyphColor.resolvedColor(with: traits), renderingMode: .alwaysOriginal) else {
                    return
                }
                glyph.draw(at: CGPoint(x: (size.width - glyph.size.width) / 2, y: (size.height - glyph.size.height) / 2))
            }
            asset.register(image, with: traits)
        }
        return asset.image(with: UITraitCollection(userInterfaceStyle: .light))
    }

    /// 40 % of the short side, as the 44 pt tiles had it, up to the 34 pt the spot sheet's cover used.
    private static func pointSize(for size: CGSize) -> CGFloat {
        min(34, (min(size.width, size.height) * 0.4).rounded())
    }

    // MARK: Functions

    public func show(_ kind: SpotKind) {
        backgroundColor = kind.tint
        glyphView.tintColor = kind.glyphColor
        glyphView.image = UIImage(systemName: kind.symbolName)
    }
}
