import ComponentKit
import PinLayout
import UIKit

/// Under From Your Photos' cards when the person shared only some photos: that only those are checked, and a way to
/// Settings. Quiet text on the section headers' margin, no card.
final class LibraryNoteCell: UICollectionViewCell {

    // MARK: Static Properties

    /// On top of the cell's margins, 4 pt in from the cards' edge, as the section headers sit.
    private static let inset: CGFloat = 12

    // MARK: Properties

    var onChange: (() -> Void)?

    private let messageLabel = Label()
    private let button = UIButton(configuration: .plain())

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        let strings = ContributeKitStrings.Contribute.FromYourPhotos.Limited.self
        messageLabel.text = strings.note
        messageLabel.font = .preferredFont(forTextStyle: .footnote)
        messageLabel.adjustsFontForContentSizeCategory = true
        messageLabel.textColor = .secondaryLabel
        messageLabel.numberOfLines = 0
        button.configuration?.title = strings.change
        button.configuration?.contentInsets = .zero
        button.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .footnote, weight: .semibold)
            return attributes
        }
        button.addAction(UIAction { [weak self] _ in self?.onChange?() }, for: .primaryActionTriggered)
        contentView.addSubview(messageLabel)
        contentView.addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func prepareForReuse() {
        super.prepareForReuse()

        onChange = nil
    }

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

    private func layout(width: CGFloat) -> CGFloat {
        let margins = contentView.layoutMargins
        let inner = max(width - margins.left - margins.right - Self.inset * 2, 0)
        messageLabel.pin
            .top(8)
            .start(margins)
            .width(inner)
            .marginStart(Self.inset)
            .sizeToFit(.width)
        let fitted = button.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude))
        button.pin
            .below(of: messageLabel)
            .start(margins)
            .width(min(inner, ceil(fitted.width)))
            .height(max(32, ceil(fitted.height)))
            .marginTop(4)
            .marginStart(Self.inset)
        return ceil(button.frame.maxY)
    }
}
