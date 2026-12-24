import ComponentKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - SuggestedPhoto

/// A photo of the person's own, offered for the spot.
struct SuggestedPhoto: Equatable {

    // MARK: Properties

    let assetID: String
    let takenAt: Date
}

extension SuggestedPhoto {
    init(_ card: LibraryMatchCard) {
        self.init(assetID: card.match.assetID, takenAt: card.match.takenAt)
    }

    init(_ asset: LibraryAsset) {
        self.init(assetID: asset.id, takenAt: asset.takenAt)
    }
}

// MARK: - NewSpotSuggestionsView

/// The person's own photos of the spot not added yet, in a row under the photos: Suggest an Edit's "From Your Photos",
/// New Spot's "Your Photos from Here". A tap adds one; its corner button opens it large. Until there are photos to show,
/// empty tiles hold their place under an invitation, so nothing moves when they arrive.
final class NewSpotSuggestionsView: UIView {

    // MARK: Types

    enum Content: Equatable {
        case hidden
        case invitation(Invitation)
        /// `isLimited`: only the photos the person shares were looked at, so it offers to change them.
        case photos([SuggestedPhoto], isLimited: Bool)
    }

    enum Invitation: Equatable {
        case ask
        /// Access is off: their photos can still be picked by hand. Not a way to Settings, which ends the app when the
        /// switch changes, and the spot being made with it.
        case denied
        case looking
        case none
        case noneShared

        // MARK: Computed Properties

        var hint: String {
            switch self {
            case .ask: ContributeKitStrings.NewSpot.PlacePhotos.Ask.hint
            case .denied: ContributeKitStrings.NewSpot.PlacePhotos.Denied.hint
            case .looking: ContributeKitStrings.NewSpot.PlacePhotos.looking
            case .none: ContributeKitStrings.NewSpot.PlacePhotos.none
            case .noneShared: ContributeKitStrings.NewSpot.PlacePhotos.noneShared
            }
        }

        var buttonTitle: String? {
            switch self {
            case .ask: ContributeKitStrings.NewSpot.PlacePhotos.Ask.button
            case .denied: ContributeKitStrings.NewSpot.PlacePhotos.Denied.button
            case .noneShared: ContributeKitStrings.Contribute.FromYourPhotos.Limited.change
            case .looking, .none: nil
            }
        }
    }

    // MARK: Static Properties

    fileprivate static let tileSide: CGFloat = 88
    fileprivate static let tileRadius: CGFloat = 14

    private static let spacing: CGFloat = 10

    // MARK: Properties

    var onAdd: ((SuggestedPhoto) -> Void)?
    var onPreview: ((_ photo: SuggestedPhoto, _ photoView: UIImageView) -> Void)?
    var onAct: ((Invitation) -> Void)?
    var onChooseMore: (() -> Void)?
    var onDismiss: (() -> Void)?

    private var content = Content.hidden
    private let header: Label
    private let hint = FormText.hint("")
    private let closeButton = UIButton(configuration: .plain())
    private let row = UIScrollView().softEdges()
    private var tiles = [SuggestionTile]()
    private let placeholders = PlaceholderTilesView()
    private let button = UIButton(configuration: .glassCapsule(title: ""))
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let moreButton = UIButton(configuration: .plain())
    private let library: PhotoLibrary

    // MARK: Lifecycle

    /// `library` is where the tiles' photos come from: the person's, or the introduction's demo shots.
    init(title: String, library: PhotoLibrary) {
        self.library = library
        header = FormText.header(title)
        super.init(frame: .zero)

        row.showsHorizontalScrollIndicator = false
        row.alwaysBounceHorizontal = true
        row.contentInsetAdjustmentBehavior = .never
        closeButton.configuration?.image = UIImage(systemName: "xmark")
        closeButton.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        closeButton.configuration?.baseForegroundColor = .secondaryLabel
        closeButton.configuration?.contentInsets = .zero
        closeButton.contentHorizontalAlignment = .trailing
        closeButton.accessibilityLabel = ContributeKitStrings.NewSpot.PlacePhotos.dismiss
        closeButton.addAction(UIAction { [weak self] _ in self?.onDismiss?() }, for: .primaryActionTriggered)
        button.addAction(UIAction { [weak self] _ in self?.act() }, for: .primaryActionTriggered)
        moreButton.configuration?.title = ContributeKitStrings.Contribute.FromYourPhotos.Limited.change
        moreButton.configuration?.contentInsets = .zero
        moreButton.configuration?.baseForegroundColor = .label
        moreButton.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.preferredFont(forTextStyle: .subheadline, weight: .semibold)
            return attributes
        }
        moreButton.addAction(UIAction { [weak self] _ in self?.onChooseMore?() }, for: .primaryActionTriggered)
        for view in [header, hint, closeButton, row, placeholders, button, spinner, moreButton] {
            addSubview(view)
        }
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        layout(width: bounds.width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(width: size.width))
    }

    /// The close button is taller than the header it's centered on.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || (!closeButton.isHidden && closeButton.frame.contains(point))
    }

    // MARK: Functions

    func show(_ content: Content) {
        guard content != self.content else {
            return
        }
        self.content = content
        isHidden = content == .hidden
        switch content {
        case .hidden:
            show([])

        case .invitation(let invitation):
            hint.text = invitation.hint
            button.configuration?.title = invitation.buttonTitle
            show([])

        case .photos(let photos, _):
            hint.text = ContributeKitStrings.NewSpot.Suggestions.hint
            show(photos)
        }
        updateVisibility()
        setNeedsLayout()
    }

    /// The photo of the tile still showing `assetID`, for the preview to land back on.
    func photoView(of assetID: String) -> UIImageView? {
        tiles.first { $0.photo?.assetID == assetID && !isHidden }?.photoView
    }

    private func updateVisibility() {
        var invitation: Invitation?
        var isLimited = false
        switch content {
        case .hidden: break
        case .invitation(let shown): invitation = shown
        case .photos(_, let limited): isLimited = limited
        }
        row.isHidden = invitation != nil
        moreButton.isHidden = !isLimited
        placeholders.isHidden = invitation == nil || invitation == NewSpotSuggestionsView.Invitation.none
        button.isHidden = invitation?.buttonTitle == nil
        closeButton.isHidden = button.isHidden
        if invitation == .looking {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
    }

    private func act() {
        if case .invitation(let invitation) = content {
            onAct?(invitation)
        }
    }

    /// Keeps the tiles of photos still shown, so they don't load again.
    private func show(_ photos: [SuggestedPhoto]) {
        var kept = [String: SuggestionTile]()
        for tile in tiles {
            if let assetID = tile.photo?.assetID {
                kept[assetID] = tile
            }
        }
        tiles = photos.map { photo in
            let tile = kept.removeValue(forKey: photo.assetID) ?? makeTile()
            tile.configure(with: photo)
            return tile
        }
        for tile in kept.values {
            tile.removeFromSuperview()
        }
    }

    private func makeTile() -> SuggestionTile {
        let tile = SuggestionTile(library: library)
        tile.onAdd = { [weak self] photo in self?.onAdd?(photo) }
        tile.onPreview = { [weak self] photo, photoView in self?.onPreview?(photo, photoView) }
        row.addSubview(tile)
        return tile
    }

    @discardableResult
    private func layout(width: CGFloat) -> CGFloat {
        let closeSide: CGFloat = 44
        header.pin
            .top()
            .start()
            .width(closeButton.isHidden ? width : width - closeSide)
            .sizeToFit(.width)
        closeButton.pin
            .top(header.frame.midY - closeSide / 2)
            .end()
            .size(closeSide)
        hint.pin
            .below(of: header)
            .start()
            .width(width)
            .marginTop(4)
            .sizeToFit(.width)
        guard row.isHidden else {
            return layoutPhotos(width: width)
        }
        guard !placeholders.isHidden else {
            return hint.frame.maxY
        }
        let buttonWidth = min(button.sizeThatFits(.zero).width, width)
        let buttonHeight = button.isHidden ? 0 : button.capsuleHeight(fitting: buttonWidth)
        placeholders.pin
            .below(of: hint)
            .start()
            .width(width)
            .height(max(Self.tileSide, buttonHeight))
            .marginTop(10)
        button.pin
            .center(to: placeholders.anchor.center)
            .width(buttonWidth)
            .height(buttonHeight)
        spinner.pin
            .center(to: placeholders.anchor.center)
        return placeholders.frame.maxY
    }

    private func layoutPhotos(width: CGFloat) -> CGFloat {
        row.pin
            .below(of: hint)
            .start()
            .width(width)
            .height(Self.tileSide)
            .marginTop(10)
        row.layoutRow(tiles, spacing: Self.spacing) { _ in CGSize(width: Self.tileSide, height: Self.tileSide) }
        guard !moreButton.isHidden else {
            return row.frame.maxY
        }
        let size = moreButton.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        moreButton.pin
            .below(of: row)
            .start()
            .width(min(size.width, width))
            .height(max(size.height, 44))
        return moreButton.frame.maxY
    }
}

// MARK: - PlaceholderTilesView

/// Empty photo tiles across the row, as many as fit whole.
private final class PlaceholderTilesView: UIView {

    // MARK: Properties

    private var tiles = [UIImageView]()

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        let spacing: CGFloat = 10
        let count = max(1, Int(((bounds.width + spacing) / (NewSpotSuggestionsView.tileSide + spacing)).rounded()))
        while tiles.count < count {
            let tile = UIImageView(image: UIImage(systemName: "photo"))
            tile.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title3)
            tile.contentMode = .center
            tile.tintColor = .quaternaryLabel
            tile.backgroundColor = .tertiarySystemFill
            tile.layer.cornerRadius = NewSpotSuggestionsView.tileRadius
            tile.layer.cornerCurve = .continuous
            tiles.append(tile)
            addSubview(tile)
        }
        let side = (bounds.width - spacing * CGFloat(count - 1)) / CGFloat(count)
        for (index, tile) in tiles.enumerated() {
            tile.isHidden = index >= count
            tile.pin
                .vertically()
                .start(CGFloat(index) * (side + spacing))
                .width(side)
        }
    }
}

// MARK: - SuggestionTile

/// One shot: the photo, a plus saying a tap adds it, and a small button that opens it large.
private final class SuggestionTile: UIControl {

    // MARK: Overridden Properties

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: isHighlighted ? 0.08 : 0.2) {
                self.photoView.alpha = self.isHighlighted ? 0.7 : 1
            }
        }
    }

    // MARK: Properties

    var onAdd: ((SuggestedPhoto) -> Void)?
    var onPreview: ((_ photo: SuggestedPhoto, _ photoView: UIImageView) -> Void)?

    private(set) var photo: SuggestedPhoto?

    let photoView = UIImageView()

    private let library: PhotoLibrary
    private let plusView = UIImageView(image: UIImage(systemName: "plus.circle.fill"))
    private let previewButton = UIButton(configuration: .glassIcon(
        "arrow.up.left.and.arrow.down.right",
        textStyle: .caption2,
        scale: .small,
    ))
    private var loading: Task<Void, Never>?

    // MARK: Lifecycle

    init(library: PhotoLibrary) {
        self.library = library
        super.init(frame: .zero)

        layer.cornerRadius = NewSpotSuggestionsView.tileRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.backgroundColor = .tertiarySystemFill
        photoView.isUserInteractionEnabled = false
        plusView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title3)
            .applying(UIImage.SymbolConfiguration(paletteColors: [.black, .white]))
        plusView.isUserInteractionEnabled = false
        previewButton.configuration?.contentInsets = .zero
        previewButton.accessibilityLabel = ContributeKitStrings.Contribute.FromYourPhotos.viewPhoto
        previewButton.addAction(UIAction { [weak self] _ in self?.preview() }, for: .primaryActionTriggered)
        addAction(UIAction { [weak self] _ in self?.add() }, for: .touchUpInside)
        for view in [photoView, plusView, previewButton] {
            addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = [.button, .image]
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: ContributeKitStrings.Contribute.FromYourPhotos.viewPhoto) { [weak self] _ in
                self?.preview()
                return true
            }
        ]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        loading?.cancel()
    }

    // MARK: Overrides

    override func accessibilityActivate() -> Bool {
        add()
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        photoView.pin
            .all()
        plusView.pin
            .bottom(6)
            .end(6)
            .sizeToFit()
        previewButton.pin
            .top(6)
            .end(6)
            .size(26)
    }

    // MARK: Functions

    func configure(with photo: SuggestedPhoto) {
        let assetID = photo.assetID
        let isNew = self.photo?.assetID != assetID
        self.photo = photo
        accessibilityLabel = ContributeKitStrings.NewSpot.Suggestions.add(
            photo.takenAt.formatted(date: .abbreviated, time: .omitted)
        )
        guard isNew else {
            return
        }
        photoView.image = nil
        loading?.cancel()
        let side = NewSpotSuggestionsView.tileSide * max(traitCollection.displayScale, 2)
        loading = Task { [library, weak self] in
            for await image in library.images(assetID, side) where !Task.isCancelled {
                self?.photoView.image = image
            }
        }
    }

    private func add() {
        photo.map { onAdd?($0) }
    }

    private func preview() {
        photo.map { onPreview?($0, photoView) }
    }
}
