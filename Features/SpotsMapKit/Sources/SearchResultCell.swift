import ComponentKit
import PinLayout
import SpotModelKit
import UIKit

final class SearchResultCell: CardListCell {

    // MARK: Properties

    private let row = SpotRowView()

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.addSubview(row)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)

        var background = UIBackgroundConfiguration.listCell().updated(for: state)
        if !state.isHighlighted, !state.isSelected {
            background.backgroundColor = .clear
        }
        backgroundConfiguration = background
    }

    override func prepareForReuse() {
        super.prepareForReuse()

        row.prepareForReuse()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        row.pin
            .vertically()
            .start(directionalLayoutMargins.leading)
            .end(directionalLayoutMargins.trailing)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width - directionalLayoutMargins.leading - directionalLayoutMargins.trailing
        let rowHeight = row.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: size.width, height: rowHeight + 16)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitted = attributes.copy() as? UICollectionViewLayoutAttributes ?? attributes
        fitted.size.height = sizeThatFits(CGSize(width: attributes.size.width, height: .greatestFiniteMagnitude)).height
        return fitted
    }

    // MARK: Functions

    func show(_ spot: SpotIndex, city: String?) {
        show(spot, detail: city.map { SpotsMapKitStrings.Search.Result.subtitle(spot.kind.title, $0) } ?? spot.kind.title)
    }

    func show(_ spot: SpotIndex, detail: String) {
        row.show(spot, detail: detail)
        accessibilityLabel = SpotsMapKitStrings.Search.Result.a11y(spot.title, detail)
        accessibilityUserInputLabels = [spot.title]
        setNeedsLayout()
    }

    func show(placeTitle: String, subtitle: String) {
        row.show(placeTitle: placeTitle, subtitle: subtitle)
        accessibilityLabel = subtitle.isEmpty ? placeTitle : SpotsMapKitStrings.Search.Result.a11y(placeTitle, subtitle)
        accessibilityUserInputLabels = [placeTitle]
        setNeedsLayout()
    }
}
