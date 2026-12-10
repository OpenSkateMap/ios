import ComponentKit
import FactoryKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - YourShotsView

/// The person's own photos of the spot, found in their library: up to three of them, how many there are, and Add Photos
/// in the spot check's capsule.
final class YourShotsView: UIView {

    // MARK: Static Properties

    private static let thumbnailSide: CGFloat = 56
    private static let thumbnailSpacing: CGFloat = 6
    private static let shownThumbnails = 3
    private static let buttonHeight: CGFloat = 40

    // MARK: Properties

    let addButton: UIButton

    @LazyInjected(\.photoLibrary) private var library

    private let thumbnails: [UIImageView]
    private let foundLabel = Label()
    private var assetIDs = [String]()
    private var loading = [Task<Void, Never>]()

    // MARK: Lifecycle

    override init(frame: CGRect) {
        var configuration = UIButton.Configuration.gray()
        configuration.cornerStyle = .capsule
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline, weight: .semibold)
            return attributes
        }
        addButton = UIButton(configuration: configuration)
        thumbnails = (0..<Self.shownThumbnails).map { _ in
            let view = UIImageView()
            view.contentMode = .scaleAspectFill
            view.clipsToBounds = true
            view.layer.cornerRadius = 12
            view.layer.cornerCurve = .continuous
            view.backgroundColor = .sheetTertiaryFill
            view.isAccessibilityElement = false
            return view
        }
        super.init(frame: frame)

        foundLabel.font = .preferredFont(forTextStyle: .subheadline, weight: .semibold)
        foundLabel.adjustsFontForContentSizeCategory = true
        foundLabel.numberOfLines = 3
        foundLabel.linesAtAccessibilitySizes = 0
        for view in thumbnails + [foundLabel, addButton] as [UIView] {
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        for task in loading {
            task.cancel()
        }
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: bounds.width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(width: size.width))
    }

    // MARK: Functions

    /// The first three photos load only when they change, so a rescan that keeps them doesn't blink.
    func show(_ cards: [LibraryMatchCard]) {
        foundLabel.text = SpotDetailKitStrings.Spot.YourShots.found(cards.count)
        addButton.configuration?.title = SpotDetailKitStrings.Spot.YourShots.add(cards.count)
        let shown = cards.prefix(Self.shownThumbnails).map(\.match.assetID)
        setNeedsLayout()
        guard shown != assetIDs else {
            return
        }
        assetIDs = shown
        for task in loading {
            task.cancel()
        }
        let side = Self.thumbnailSide * max(traitCollection.displayScale, 2)
        loading = zip(thumbnails, shown).map { view, assetID in
            view.image = nil
            return Task { [library, weak view] in
                for await image in library.images(assetID, side) where !Task.isCancelled {
                    view?.image = image
                }
            }
        }
    }

    @discardableResult
    private func layout(width: CGFloat) -> CGFloat {
        let side = Self.thumbnailSide
        let count = min(assetIDs.count, thumbnails.count)
        let stacks = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        for (index, view) in thumbnails.enumerated() {
            view.isHidden = index >= count
            view.pin
                .top()
                .start(CGFloat(index) * (side + Self.thumbnailSpacing))
                .size(side)
        }
        let photosWidth = CGFloat(count) * side + CGFloat(max(count - 1, 0)) * Self.thumbnailSpacing
        if stacks {
            foundLabel.pin
                .top(side + 10)
                .start()
                .width(width)
                .sizeToFit(.width)
        } else {
            foundLabel.pin
                .start(photosWidth + 14)
                .width(width - photosWidth - 14)
                .sizeToFit(.width)
            foundLabel.pin
                .top(max((side - foundLabel.frame.height) / 2, 0))
        }
        let top = max(side, foundLabel.frame.maxY) + 12
        let buttonHeight = max(
            Self.buttonHeight,
            ceil(addButton.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height),
        )
        addButton.pin
            .top(top)
            .start()
            .width(width)
            .height(buttonHeight)
        return addButton.frame.maxY
    }
}
