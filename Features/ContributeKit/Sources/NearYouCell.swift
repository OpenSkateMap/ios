import ComponentKit
import FactoryKit
import ImageKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - NearYouCell

/// A spot in Near You: its cover (or its art), the name, how far and what's there, what it's missing, and Add Photos.
final class NearYouCell: UICollectionViewCell {

    // MARK: Static Properties

    static let width: CGFloat = 168

    private static let photoAspect: CGFloat = 132 / 168
    private static let inset: CGFloat = 12

    // MARK: Overridden Properties

    override var isHighlighted: Bool {
        didSet {
            contentView.alpha = isHighlighted ? 0.7 : 1
        }
    }

    // MARK: Properties

    var onAddPhotos: (() -> Void)?

    @Injected(\.thumbHashRenderer) private var renderer
    @Injected(\.imageLoader) private var loader
    @Injected(\.photoURLBuilder) private var urls

    private let photoView = UIImageView()
    private let artView = SpotArtView()
    private let titleLabel = Label()
    private let detailLabel = Label()
    private let askLabel = Label()
    private let addButton = UIButton(configuration: NearYouCell.addPhotosConfiguration())
    private var loading: Task<Void, Never>?
    /// The cover on screen or on its way, so a reconfigure with the same one doesn't flash the placeholder.
    private var shownCover: (spotID: SpotIndex.ID, key: String?)?

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.backgroundColor = .secondarySystemBackground
        contentView.layer.cornerRadius = 20
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        photoView.clipsToBounds = true
        photoView.contentMode = .scaleAspectFill
        photoView.addSubview(artView)
        titleLabel.font = .preferredFont(forTextStyle: .subheadline, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.linesAtAccessibilitySizes = 2
        detailLabel.font = .preferredFont(forTextStyle: .footnote)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.linesAtAccessibilitySizes = 2
        askLabel.font = .preferredFont(forTextStyle: .footnote)
        askLabel.adjustsFontForContentSizeCategory = true
        askLabel.numberOfLines = 2
        askLabel.linesAtAccessibilitySizes = 0
        addButton.addAction(UIAction { [weak self] _ in self?.onAddPhotos?() }, for: .primaryActionTriggered)
        for view in [photoView, titleLabel, detailLabel, askLabel, addButton] {
            contentView.addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: ContributeKitStrings.Contribute.NearYou.addPhotos) { [weak self] _ in
                self?.onAddPhotos?()
                return true
            }
        ]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func prepareForReuse() {
        super.prepareForReuse()

        loading?.cancel()
        loading = nil
        shownCover = nil
        photoView.image = nil
        onAddPhotos = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: contentView.bounds.width)
    }

    // MARK: Static Functions

    /// The small primary capsule a spot without a photo gets: Spot Submitted's next spots use it too.
    static func addPhotosConfiguration() -> UIButton.Configuration {
        cardCapsuleConfiguration(title: ContributeKitStrings.Contribute.NearYou.addPhotos)
    }

    /// The primary capsule at a card's foot.
    static func cardCapsuleConfiguration(title: String) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.primaryCapsule(title: title)
        configuration.buttonSize = .small
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 12)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline, weight: .semibold)
            return attributes
        }
        return configuration
    }

    static func detail(for spot: NearYou.Spot) -> String {
        let distance = spot.distanceMeters.map { meters in
            Measurement(value: Double(meters), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        }
        let what = spot.spot.obstacles.first.map(SpotObstacle.title(of:)) ?? spot.spot.kind.title
        return [distance, what].compactMap(\.self).joined(separator: " · ")
    }

    /// The tallest of these cards at `width`, measured with the text they'd show and room for the longest ask, so the
    /// row keeps its height whichever asks it holds.
    static func height(fitting spots: [NearYou.Spot], width: CGFloat, traits: UITraitCollection) -> CGFloat {
        let sizing = NearYouCell()
        sizing.traitOverrides.preferredContentSizeCategory = traits.preferredContentSizeCategory
        return spots.flatMap { spot -> [CGFloat] in
            sizing.showText(for: spot)
            return NearYou.Ask.allCases.map { ask in
                sizing.askLabel.text = ask.title
                return sizing.height(fitting: width)
            }
        }.max() ?? 0
    }

    // MARK: Functions

    func configure(with spot: NearYou.Spot) {
        let index = spot.spot
        let hasPhoto = index.coverKey != nil
        showText(for: spot)
        askLabel.text = spot.ask?.title
        accessibilityLabel = index.title
        accessibilityValue = [detailLabel.text, spot.ask?.title].compactMap(\.self).joined(separator: ", ")
        accessibilityUserInputLabels = [index.title]
        photoView.backgroundColor = index.kind.tint
        artView.show(index.kind)
        artView.isHidden = hasPhoto
        setNeedsLayout()
        if let shownCover, shownCover.spotID == index.id, shownCover.key == index.coverKey {
            return
        }
        shownCover = (index.id, index.coverKey)
        photoView.image = nil
        loading?.cancel()
        let photoURL = index.coverKey.flatMap { urls.url(for: $0, size: .card, scale: traitCollection.displayScale) }
        loading = photoURL == nil
            ? nil
            : Task { [renderer, loader, weak self] in
                if let thumbhash = index.coverThumbhash, let placeholder = await renderer.image(base64: thumbhash) {
                    guard !Task.isCancelled else {
                        return
                    }
                    self?.showPhoto(placeholder)
                }
                guard let photoURL, let photo = try? await loader.photo(photoURL, .card), !Task.isCancelled else {
                    return
                }
                self?.showPhoto(photo)
            }
    }

    private func showText(for spot: NearYou.Spot) {
        titleLabel.text = spot.spot.title
        detailLabel.text = Self.detail(for: spot)
    }

    private func showPhoto(_ image: UIImage) {
        photoView.image = image
    }

    private func height(fitting width: CGFloat) -> CGFloat {
        layout(width: width)
        return askLabel.frame.maxY + 8 + addButton.frame.height + Self.inset
    }

    private func layout(width: CGFloat) {
        let inset = Self.inset
        let inner = width - inset * 2
        photoView.pin
            .top()
            .start()
            .width(width)
            .height((width * Self.photoAspect).rounded())
        artView.pin
            .all()
        titleLabel.pin
            .below(of: photoView)
            .start(inset)
            .width(inner)
            .marginTop(10)
            .sizeToFit(.width)
        detailLabel.pin
            .below(of: titleLabel)
            .start(inset)
            .width(inner)
            .marginTop(1)
            .sizeToFit(.width)
        askLabel.pin
            .below(of: detailLabel)
            .start(inset)
            .width(inner)
            .marginTop(4)
            .sizeToFit(.width)
        let buttonHeight = max(36, ceil(addButton.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude)).height))
        // At the card's foot, so every card in the row lines its button up whatever its text.
        addButton.pin
            .top(max(askLabel.frame.maxY + 8, contentView.bounds.height - inset - buttonHeight))
            .start(inset)
            .width(inner)
            .height(buttonHeight)
    }
}

extension NearYou.Ask {
    var title: String {
        switch self {
        case .noPhoto: ContributeKitStrings.Contribute.NearYou.Ask.noPhoto
        case .onePhoto: ContributeKitStrings.Contribute.NearYou.Ask.onePhoto
        case .noObstacles: ContributeKitStrings.Contribute.NearYou.Ask.noObstacles
        }
    }
}
