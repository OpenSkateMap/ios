import ComponentKit
import PinLayout
import UIKit

/// A card in Contribute's list on the screen's margins: the curator invite and the check at a spot.
final class ContributeCardCell: UICollectionViewListCell {

    // MARK: Static Properties

    static let padding: CGFloat = 16

    // MARK: Properties

    let card = UIView()

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        card.backgroundColor = .secondarySystemBackground
        card.layer.cornerRadius = 20
        card.layer.cornerCurve = .continuous
        contentView.addSubview(card)
        backgroundConfiguration = .clear()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        _ = layoutCard(width: contentView.bounds.width)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitted = attributes.copy() as? UICollectionViewLayoutAttributes ?? attributes
        fitted.size.height = layoutCard(width: attributes.size.width)
        return fitted
    }

    // MARK: Functions

    /// Lays out the card's content for `width` inside the padding and returns its height.
    func layoutContent(width _: CGFloat) -> CGFloat {
        0
    }

    private func layoutCard(width: CGFloat) -> CGFloat {
        let margins = contentView.layoutMargins
        let inner = max(width - margins.left - margins.right, 0)
        let height = layoutContent(width: inner - Self.padding * 2) + Self.padding * 2
        card.pin
            .top(6)
            .start(margins)
            .width(inner)
            .height(height)
        return height + 12
    }
}
