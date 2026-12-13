import ComponentKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - NewSpotSuggestionsView

/// Suggest an Edit's "From Your Photos": the person's shots of the spot not added yet, in a row under the photos. A tap
/// adds one; its corner button opens it large.
final class NewSpotSuggestionsView: UIView {

    // MARK: Static Properties

    fileprivate static let tileSide: CGFloat = 88

    private static let spacing: CGFloat = 10

    // MARK: Properties

    var onAdd: ((LibraryMatchCard) -> Void)?
    var onPreview: ((_ card: LibraryMatchCard, _ photoView: UIImageView) -> Void)?

    private let header = FormText.header(ContributeKitStrings.Contribute.FromYourPhotos.header)
    private let hint = FormText.hint(ContributeKitStrings.NewSpot.Suggestions.hint)
    private let row = UIScrollView().softEdges()
    private var tiles = [SuggestionTile]()
    private let library: PhotoLibrary

    // MARK: Lifecycle

    /// `library` is where the tiles' photos come from: the person's, or the introduction's demo shots.
    init(library: PhotoLibrary) {
        self.library = library
        super.init(frame: .zero)

        row.showsHorizontalScrollIndicator = false
        row.alwaysBounceHorizontal = true
        row.contentInsetAdjustmentBehavior = .never
        for view in [header, hint, row] {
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

    // MARK: Functions

    /// Keeps the tiles of cards still shown, so their photos don't load again.
    func show(_ cards: [LibraryMatchCard]) {
        isHidden = cards.isEmpty
        guard cards != tiles.compactMap(\.card) else {
            return
        }
        var kept = [String: SuggestionTile]()
        for tile in tiles {
            if let assetID = tile.card?.match.assetID {
                kept[assetID] = tile
            }
        }
        tiles = cards.map { card in
            let tile = kept.removeValue(forKey: card.match.assetID) ?? makeTile()
            tile.configure(with: card)
            return tile
        }
        for tile in kept.values {
            tile.removeFromSuperview()
        }
        setNeedsLayout()
    }

    /// The photo of the tile still showing `assetID`, for the preview to land back on.
    func photoView(of assetID: String) -> UIImageView? {
        tiles.first { $0.card?.match.assetID == assetID && !isHidden }?.photoView
    }

    private func makeTile() -> SuggestionTile {
        let tile = SuggestionTile(library: library)
        tile.onAdd = { [weak self] card in self?.onAdd?(card) }
        tile.onPreview = { [weak self] card, photoView in self?.onPreview?(card, photoView) }
        row.addSubview(tile)
        return tile
    }

    @discardableResult
    private func layout(width: CGFloat) -> CGFloat {
        header.pin
            .top()
            .start()
            .width(width)
            .sizeToFit(.width)
        hint.pin
            .below(of: header)
            .start()
            .width(width)
            .marginTop(4)
            .sizeToFit(.width)
        row.pin
            .below(of: hint)
            .start()
            .width(width)
            .height(Self.tileSide)
            .marginTop(10)
        row.layoutRow(tiles, spacing: Self.spacing) { _ in CGSize(width: Self.tileSide, height: Self.tileSide) }
        return row.frame.maxY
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

    var onAdd: ((LibraryMatchCard) -> Void)?
    var onPreview: ((_ card: LibraryMatchCard, _ photoView: UIImageView) -> Void)?

    private(set) var card: LibraryMatchCard?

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

        layer.cornerRadius = 14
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

    func configure(with card: LibraryMatchCard) {
        let assetID = card.match.assetID
        let isNew = self.card?.match.assetID != assetID
        self.card = card
        accessibilityLabel = ContributeKitStrings.NewSpot.Suggestions.add(
            card.match.takenAt.formatted(date: .abbreviated, time: .omitted)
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
        card.map { onAdd?($0) }
    }

    private func preview() {
        card.map { onPreview?($0, photoView) }
    }
}
