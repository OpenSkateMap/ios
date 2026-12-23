import ComponentKit
import FactoryKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - LibraryMatchPreviewController

/// A library photo, large and zoomable, over its question (or its day) and its answers: Not This One only when `onSkip`
/// is set.
final class LibraryMatchPreviewController: UIViewController {

    // MARK: Static Properties

    private static let maximumZoomScale: CGFloat = 4
    private static let doubleTapZoomScale: CGFloat = 2.5
    private static let margin: CGFloat = 16

    // MARK: Computed Properties

    private var isZoomedIn: Bool {
        scrollView.isZooming || scrollView.isZoomBouncing || scrollView.zoomScale > scrollView.minimumZoomScale + 0.01
    }

    // MARK: Properties

    var onAdd: (() -> Void)?
    var onSkip: (() -> Void)?

    @Injected(\.photoLibrary) private var library

    private let assetID: String
    private let scrollView = UIScrollView().softEdges()
    private let imageView = UIImageView()
    private let closeButton = UIButton(configuration: .glassIcon("xmark", textStyle: .body, scale: .medium))
    private let questionLabel = Label()
    private let skipButton = UIButton(configuration: .glassCapsule(title: ContributeKitStrings.Contribute.FromYourPhotos.skip))
    private let addButton =
        UIButton(configuration: .primaryCapsule(title: ContributeKitStrings.Contribute.FromYourPhotos.addToSpot))
    private let doubleTap = UITapGestureRecognizer()
    private var loading: Task<Void, Never>?
    /// The stage and photo the photo was last fitted to, so a layout pass with neither changed keeps the zoom.
    private var fitted: (stage: CGSize, photo: CGSize)?
    /// A sharper photo arrived while zoomed: it's fitted once the zoom is back out.
    private var refitsWhenZoomedOut = false

    // MARK: Lifecycle

    /// `placeholder` is the photo as its tile shows it now, so the preview opens on a picture.
    init(assetID: String, title: String, placeholder: UIImage?) {
        self.assetID = assetID
        super.init(nibName: nil, bundle: nil)

        questionLabel.text = title
        imageView.image = placeholder
        modalPresentationStyle = .fullScreen
    }

    convenience init(card: LibraryMatchCard, placeholder: UIImage?) {
        self.init(assetID: card.match.assetID, title: LibraryMatchCell.question(for: card), placeholder: placeholder)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        loading?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground
        view.accessibilityViewIsModal = true
        scrollView.delegate = self
        scrollView.maximumZoomScale = Self.maximumZoomScale
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = .image
        questionLabel.font = .preferredFont(forTextStyle: .headline)
        questionLabel.adjustsFontForContentSizeCategory = true
        questionLabel.numberOfLines = 0
        questionLabel.textAlignment = .center
        imageView.accessibilityLabel = questionLabel.text
        closeButton.accessibilityLabel = ComponentKitStrings.OptionSheet.close
        closeButton.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .primaryActionTriggered)
        skipButton.isHidden = onSkip == nil
        skipButton.addAction(UIAction { [weak self] _ in self?.onSkip?() }, for: .primaryActionTriggered)
        addButton.addAction(UIAction { [weak self] _ in self?.onAdd?() }, for: .primaryActionTriggered)
        doubleTap.numberOfTapsRequired = 2
        doubleTap.addTarget(self, action: #selector(doubleTapped))
        imageView.addGestureRecognizer(doubleTap)
        scrollView.addSubview(imageView)
        for subview in [scrollView, closeButton, questionLabel, skipButton, addButton] {
            view.addSubview(subview)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        let margin = Self.margin
        let safe = view.pin.safeArea
        closeButton.pin
            .top(safe.top + 8)
            .start(safe)
            .size(44)
            .marginStart(margin)
        let rowWidth = view.bounds.width - safe.left - safe.right - margin * 2
        let stacks = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let buttons = (stacks ? [addButton, skipButton] : [skipButton, addButton]).filter { !$0.isHidden }
        let frames = RowLayout.frames(
            for: buttons,
            width: rowWidth,
            spacing: 12,
            stacks: stacks,
            displayScale: traitCollection.displayScale,
        ) { button, width in
            button.capsuleHeight(fitting: width)
        }
        let top = view.bounds.height - safe.bottom - 12 - (frames.map(\.maxY).max() ?? 0)
        for (button, frame) in zip(buttons, frames) {
            button.pin
                .top(top + frame.minY)
                .start(safe)
                .size(frame.size)
                .marginStart(margin + frame.minX)
        }
        questionLabel.pin
            .horizontally(safe)
            .marginHorizontal(margin)
            .sizeToFit(.width)
        questionLabel.pin
            .top(top - 16 - questionLabel.frame.height)
        scrollView.pin
            .below(of: closeButton)
            .above(of: questionLabel)
            .horizontally()
            .marginVertical(12)
        fitPhoto()
        if loading == nil {
            loadPhoto()
        }
    }

    // MARK: Overrides

    override func accessibilityPerformEscape() -> Bool {
        dismiss(animated: true)
        return true
    }

    // MARK: Functions

    private func loadPhoto() {
        let side = min(view.bounds.width, view.bounds.height) * traitCollection.displayScale
        loading = Task { [library, assetID, weak self] in
            for await image in library.images(assetID, side) where !Task.isCancelled {
                self?.imageView.image = image
                self?.fitPhoto()
            }
        }
    }

    /// The photo whole inside the stage at the smallest zoom, centred.
    private func fitPhoto() {
        let stage = scrollView.bounds.size
        guard let photo = imageView.image?.size, photo.width > 0, photo.height > 0, stage.width > 0, stage.height > 0 else {
            return
        }
        let shape = CGSize(width: 1, height: (photo.height / photo.width * 100).rounded() / 100)
        if let fitted, fitted.stage == stage, fitted.photo == shape {
            return
        }
        if let fitted, fitted.stage == stage, isZoomedIn {
            refitsWhenZoomedOut = true
            return
        }
        refitsWhenZoomedOut = false
        fitted = (stage, shape)
        let scale = min(stage.width / photo.width, stage.height / photo.height)
        scrollView.zoomScale = 1
        imageView.frame = CGRect(x: 0, y: 0, width: (photo.width * scale).rounded(), height: (photo.height * scale).rounded())
        scrollView.contentSize = imageView.frame.size
        centerPhoto()
    }

    private func centerPhoto() {
        let stage = scrollView.bounds.size
        let content = imageView.frame.size
        let horizontal = max((stage.width - content.width) / 2, 0)
        let vertical = max((stage.height - content.height) / 2, 0)
        scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }
}

// MARK: Actions

extension LibraryMatchPreviewController {
    @objc
    private func doubleTapped(_ recognizer: UITapGestureRecognizer) {
        if scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 {
            scrollView.setZoomScale(1, animated: true)
            return
        }
        let point = recognizer.location(in: imageView)
        let scale = Self.doubleTapZoomScale
        let size = CGSize(width: scrollView.bounds.width / scale, height: scrollView.bounds.height / scale)
        scrollView.zoom(
            to: CGRect(origin: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2), size: size),
            animated: true,
        )
    }
}

// MARK: UIScrollViewDelegate

extension LibraryMatchPreviewController: UIScrollViewDelegate {
    func viewForZooming(in _: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_: UIScrollView) {
        centerPhoto()
    }

    func scrollViewDidEndZooming(_: UIScrollView, with _: UIView?, atScale _: CGFloat) {
        if refitsWhenZoomedOut, !isZoomedIn {
            fitPhoto()
        }
    }
}
