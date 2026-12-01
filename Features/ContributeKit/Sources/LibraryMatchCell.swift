import ComponentKit
import FactoryKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
import UIKit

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

    var onPreview: (() -> Void)?
    var onAdd: (() -> Void)?
    var onSkip: (() -> Void)?

    @Injected(\.photoLibrary) private var library

    private let photoView = UIImageView()
    private let previewControl = UIControl()
    private let questionLabel = Label()
    private let skipButton = UIButton(configuration: .glass())
    private let addButton = UIButton(
        configuration: NearYouCell.cardCapsuleConfiguration(title: ContributeKitStrings.Contribute.FromYourPhotos.addToSpot)
    )
    private var loading: Task<Void, Never>?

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
        previewControl.addAction(UIAction { [weak self] _ in self?.onPreview?() }, for: .touchUpInside)
        previewControl.addAction(UIAction { [weak self] _ in self?.press(true) }, for: [.touchDown, .touchDragEnter])
        previewControl.addAction(
            UIAction { [weak self] _ in self?.press(false) },
            for: [.touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel],
        )
        skipButton.addAction(UIAction { [weak self] _ in self?.onSkip?() }, for: .primaryActionTriggered)
        addButton.addAction(UIAction { [weak self] _ in self?.onAdd?() }, for: .primaryActionTriggered)
        for view in [photoView, previewControl, questionLabel, skipButton, addButton] {
            contentView.addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: ContributeKitStrings.Contribute.FromYourPhotos.viewPhoto) { [weak self] _ in
                self?.onPreview?()
                return true
            },
            UIAccessibilityCustomAction(name: ContributeKitStrings.Contribute.FromYourPhotos.addToSpot) { [weak self] _ in
                self?.onAdd?()
                return true
            },
            UIAccessibilityCustomAction(name: ContributeKitStrings.Contribute.FromYourPhotos.skip) { [weak self] _ in
                self?.onSkip?()
                return true
            },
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
        photoView.image = nil
        photoView.alpha = 1
        onPreview = nil
        onAdd = nil
        onSkip = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: contentView.bounds.width)
    }

    override func accessibilityActivate() -> Bool {
        onAdd?()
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
        loading?.cancel()
        let side = Self.width * traitCollection.displayScale
        let assetID = card.match.assetID
        loading = Task { [library, weak self] in
            for await image in library.images(assetID, side) where !Task.isCancelled {
                self?.photoView.image = image
            }
        }
        setNeedsLayout()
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
