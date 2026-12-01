import ComponentKit
import PinLayout
import UIKit

/// A card in Contribute's list on the screen's margins, around one view sized by its `sizeThatFits`: the curator
/// invite and the check at a spot.
final class ContributeCardCell: UICollectionViewListCell {

    // MARK: Static Properties

    private static let padding: CGFloat = 16

    // MARK: Properties

    private(set) var content: UIView?

    private let card = UIView()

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

        _ = layout(width: contentView.bounds.width)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitted = attributes.copy() as? UICollectionViewLayoutAttributes ?? attributes
        fitted.size.height = layout(width: attributes.size.width)
        return fitted
    }

    // MARK: Functions

    /// The card's view, made once per cell: the same kind comes back on reuse.
    func content<View: UIView>(_ make: () -> View) -> View {
        if let view = content as? View {
            return view
        }
        content?.removeFromSuperview()
        let view = make()
        card.addSubview(view)
        content = view
        return view
    }

    private func layout(width: CGFloat) -> CGFloat {
        let margins = contentView.layoutMargins
        let inner = max(width - margins.left - margins.right, 0)
        let contentWidth = max(inner - Self.padding * 2, 0)
        let contentHeight = content?.sizeThatFits(CGSize(width: contentWidth, height: .greatestFiniteMagnitude)).height ?? 0
        card.pin
            .top(6)
            .start(margins)
            .width(inner)
            .height(contentHeight + Self.padding * 2)
        content?.pin
            .top(Self.padding)
            .start(Self.padding)
            .width(contentWidth)
            .height(contentHeight)
        return card.frame.maxY + 6
    }
}
