public import SpotModelKit
public import UIKit

// MARK: - SpotArtView

/// A spot's `SpotArt` filling the view, drawn again when its size, appearance or scale changes. Put it inside the view
/// a photo would fill, so it takes that view's corners, and hide it once there's a photo.
public final class SpotArtView: UIView {

    // MARK: Types

    private struct Rendered: Equatable {
        let kind: SpotKind
        let id: String
        let size: CGSize
        let style: UIUserInterfaceStyle
        let scale: CGFloat
    }

    // MARK: Properties

    private var spot: (kind: SpotKind, id: String)?
    private var rendered: Rendered?

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        super.init(frame: frame)

        isUserInteractionEnabled = false
        isAccessibilityElement = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: Self, _) in
            self.render()
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        render()
    }

    // MARK: Functions

    public func show(_ kind: SpotKind, id: String) {
        spot = (kind, id)
        render()
    }

    private func render() {
        guard let spot, bounds.width > 0, bounds.height > 0 else {
            return
        }
        let wanted = Rendered(
            kind: spot.kind,
            id: spot.id,
            size: bounds.size,
            style: traitCollection.userInterfaceStyle,
            scale: traitCollection.displayScale,
        )
        guard wanted != rendered else {
            return
        }
        rendered = wanted
        let image = SpotArt.image(kind: spot.kind, id: spot.id, size: bounds.size, traits: traitCollection)
        layer.contents = image.cgImage
        layer.contentsScale = image.scale
    }
}
