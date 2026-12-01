import ComponentKit
import FactoryKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - LibraryMatchCell

/// A photo from the person's library taken at a spot: the photo, which opens large when tapped, a small ✕ in its corner
/// that skips it, "Shot this at <spot> in <year>?" under it and Add to Spot at the card's foot.
final class LibraryMatchCell: UICollectionViewCell {

    // MARK: Static Properties

    static let width: CGFloat = 200

    private static let photoAspect: CGFloat = 3 / 4
    private static let inset: CGFloat = 12
    private static let skipSide: CGFloat = 32
    private static let buttonSpacing: CGFloat = 10

    // MARK: Computed Properties

    /// What the preview grows out of and lands back on.
    var photoSourceView: UIImageView {
        photoView
    }

    // MARK: Properties

    /// Each gets the asset the card holds: Add only once that asset's photo is on the card.
    var onPreview: ((_ assetID: String) -> Void)?
    var onAdd: ((_ assetID: String) -> Void)?
    var onSkip: ((_ assetID: String) -> Void)?

    /// The asset whose photo is on the card; nil while the card's asset is still loading.
    private(set) var shownAssetID: String?

    @Injected(\.photoLibrary) private var library

    private let photoView = UIImageView()
    private let previewControl = UIControl()
    private let questionLabel = Label()
    private let skipButton = HitTargetButton(configuration: .glass())
    private let addButton = UIButton(
        configuration: NearYouCell.cardCapsuleConfiguration(title: ContributeKitStrings.Contribute.FromYourPhotos.addToSpot)
    )
    private var loading: Task<Void, Never>?
    private var assetID: String?

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.backgroundColor = .secondarySystemBackground
        contentView.layer.cornerRadius = 20
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        photoView.clipsToBounds = true
        photoView.contentMode = .scaleAspectFill
        photoView.backgroundColor = .tertiarySystemFill
        questionLabel.font = .preferredFont(forTextStyle: .subheadline, weight: .semibold)
        questionLabel.adjustsFontForContentSizeCategory = true
        questionLabel.numberOfLines = 3
        questionLabel.linesAtAccessibilitySizes = 0
        skipButton.configuration?.image = UIImage(systemName: "xmark")
        skipButton.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            pointSize: 11,
            weight: .bold,
        )
        skipButton.configuration?.cornerStyle = .capsule
        skipButton.configuration?.contentInsets = .zero
        previewControl.addAction(UIAction { [weak self] _ in self?.preview() }, for: .touchUpInside)
        previewControl.addAction(UIAction { [weak self] _ in self?.press(true) }, for: [.touchDown, .touchDragEnter])
        previewControl.addAction(
            UIAction { [weak self] _ in self?.press(false) },
            for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel],
        )
        skipButton.addAction(UIAction { [weak self] _ in self?.skip() }, for: .primaryActionTriggered)
        addButton.addAction(UIAction { [weak self] _ in self?.add() }, for: .primaryActionTriggered)
        for view in [photoView, previewControl, questionLabel, skipButton, addButton] {
            contentView.addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        showAddable()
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
        assetID = nil
        shownAssetID = nil
        photoView.image = nil
        photoView.alpha = 1
        showAddable()
        onPreview = nil
        onAdd = nil
        onSkip = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: contentView.bounds.width)
    }

    override func accessibilityActivate() -> Bool {
        guard shownAssetID != nil else {
            return false
        }
        add()
        return true
    }

    // MARK: Static Functions

    /// The year it was taken, or the month when that's this year.
    static func question(for card: LibraryMatchCard, now: Date = .now, calendar: Calendar = .current) -> String {
        let strings = ContributeKitStrings.Contribute.FromYourPhotos.Question.self
        let takenAt = card.match.takenAt
        if calendar.isDate(takenAt, equalTo: now, toGranularity: .year) {
            return strings.month(card.spotTitle, takenAt.formatted(.dateTime.month(.wide)))
        }
        return strings.year(card.spotTitle, takenAt.formatted(.dateTime.year()))
    }

    /// The tallest of these cards at `width`, measured with the text they'd show.
    static func height(fitting cards: [LibraryMatchCard], width: CGFloat, traits: UITraitCollection) -> CGFloat {
        let sizing = LibraryMatchCell()
        sizing.traitOverrides.preferredContentSizeCategory = traits.preferredContentSizeCategory
        return cards.map { card in
            sizing.questionLabel.text = question(for: card)
            return sizing.height(fitting: width)
        }.max() ?? 0
    }

    // MARK: Functions

    func configure(with card: LibraryMatchCard) {
        questionLabel.text = Self.question(for: card)
        accessibilityLabel = questionLabel.text
        accessibilityUserInputLabels = [card.spotTitle]
        setNeedsLayout()
        let assetID = card.match.assetID
        guard assetID != self.assetID else {
            return
        }
        self.assetID = assetID
        shownAssetID = nil
        photoView.image = nil
        showAddable()
        loading?.cancel()
        let side = Self.width * traitCollection.displayScale
        loading = Task { [library, weak self] in
            for await image in library.images(assetID, side) where !Task.isCancelled {
                self?.show(image, of: assetID)
            }
        }
    }

    /// The photo of `assetID` on the card, once it's still the card's asset.
    func show(_ image: UIImage, of assetID: String) {
        guard assetID == self.assetID else {
            return
        }
        photoView.image = image
        if shownAssetID != assetID {
            shownAssetID = assetID
            showAddable()
        }
    }

    private func preview() {
        assetID.map { onPreview?($0) }
    }

    private func add() {
        shownAssetID.map { onAdd?($0) }
    }

    private func skip() {
        assetID.map { onSkip?($0) }
    }

    /// Add to Spot, as a button and for VoiceOver, only once the card shows the photo it would add.
    private func showAddable() {
        let canAdd = shownAssetID != nil
        addButton.isEnabled = canAdd
        let strings = ContributeKitStrings.Contribute.FromYourPhotos.self
        let view = UIAccessibilityCustomAction(name: strings.viewPhoto) { [weak self] _ in
            self?.preview()
            return true
        }
        let add = UIAccessibilityCustomAction(name: strings.addToSpot) { [weak self] _ in
            self?.add()
            return true
        }
        let skip = UIAccessibilityCustomAction(name: strings.skip) { [weak self] _ in
            self?.skip()
            return true
        }
        accessibilityCustomActions = canAdd ? [view, add, skip] : [view, skip]
    }

    private func height(fitting width: CGFloat) -> CGFloat {
        layout(width: width)
        return questionLabel.frame.maxY + Self.buttonSpacing + buttonHeight(fitting: width) + Self.inset
    }

    private func buttonHeight(fitting width: CGFloat) -> CGFloat {
        let inner = CGSize(width: width - Self.inset * 2, height: .greatestFiniteMagnitude)
        return max(36, ceil(addButton.sizeThatFits(inner).height))
    }

    /// The photo dims a little while it's held, as a button's title would.
    private func press(_ pressed: Bool) {
        UIView.animate(withDuration: pressed ? 0.08 : 0.2) {
            self.photoView.alpha = pressed ? 0.7 : 1
        }
    }

    private func layout(width: CGFloat) {
        let inset = Self.inset
        let inner = width - inset * 2
        photoView.pin
            .top()
            .start()
            .width(width)
            .height((width * Self.photoAspect).rounded())
        previewControl.pin
            .top()
            .start()
            .width(width)
            .height(photoView.frame.height)
        skipButton.pin
            .top(8)
            .end(8)
            .size(Self.skipSide)
        questionLabel.pin
            .below(of: photoView)
            .start(inset)
            .width(inner)
            .marginTop(10)
            .sizeToFit(.width)
        let buttonHeight = buttonHeight(fitting: width)
        // At the card's foot, so every card in the row lines its button up whatever its question.
        addButton.pin
            .top(max(questionLabel.frame.maxY + Self.buttonSpacing, contentView.bounds.height - inset - buttonHeight))
            .start(inset)
            .width(inner)
            .height(buttonHeight)
    }
}

// MARK: - HitTargetButton

/// A small button that still takes a 44 pt tap.
private final class HitTargetButton: UIButton {

    // MARK: Static Properties

    private static let minimumSide: CGFloat = 44

    // MARK: Overrides

    override func point(inside point: CGPoint, with _: UIEvent?) -> Bool {
        let dx = min((bounds.width - Self.minimumSide) / 2, 0)
        let dy = min((bounds.height - Self.minimumSide) / 2, 0)
        return bounds.insetBy(dx: dx, dy: dy).contains(point)
    }
}
