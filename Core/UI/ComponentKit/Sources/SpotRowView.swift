import ImageKit
import PinLayout
public import SpotModelKit
public import UIKit

// MARK: - SpotRowView

/// A spot as a list row: its cover (or its kind's art) in a 44 pt rounded square, the name, and a line under it. A place
/// that isn't a spot shows a pin in a circle instead. The host is the VoiceOver element; the row only reads as its
/// title and detail when it stands alone.
public final class SpotRowView: UIView {

    // MARK: Static Properties

    public static let thumbnailSide: CGFloat = 44

    private static let gap: CGFloat = 14

    // MARK: Properties

    private let thumbnailView = UIImageView()
    private let glyphView = UIImageView()
    private let artView = SpotArtView()
    private let titleLabel = Label()
    private let subtitleLabel = Label()
    private let loader = PhotoLoader()

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        super.init(frame: frame)

        thumbnailView.contentMode = .scaleAspectFill
        thumbnailView.clipsToBounds = true
        thumbnailView.layer.cornerRadius = 10
        thumbnailView.layer.cornerCurve = .continuous
        thumbnailView.addSubview(artView)
        glyphView.contentMode = .center
        glyphView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.linesAtAccessibilitySizes = 0
        subtitleLabel.font = .preferredFont(forTextStyle: .subheadline)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.linesAtAccessibilitySizes = 0
        subtitleLabel.textColor = .secondaryLabel
        for view in [thumbnailView, glyphView, titleLabel, subtitleLabel] {
            addSubview(view)
        }
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        thumbnailView.pin
            .vCenter()
            .start()
            .size(Self.thumbnailSide)
        artView.pin
            .all()
        glyphView.pin
            .center(to: thumbnailView.anchor.center)
            .size(Self.thumbnailSide)
        let textStart = Self.thumbnailSide + Self.gap
        let width = bounds.width - textStart
        titleLabel.pin
            .start(textStart)
            .width(width)
            .sizeToFit(.width)
        subtitleLabel.pin
            .start(textStart)
            .width(width)
            .sizeToFit(.width)
        let textHeight = titleLabel.frame.height + (subtitleLabel.text == nil ? 0 : subtitleLabel.frame.height + 2)
        titleLabel.pin
            .top((bounds.height - textHeight) / 2)
        subtitleLabel.pin
            .below(of: titleLabel)
            .marginTop(2)
    }

    override public func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width - Self.thumbnailSide - Self.gap
        let title = titleLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let subtitle = subtitleLabel.text == nil
            ? 0
            : subtitleLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height + 2
        return CGSize(width: size.width, height: max(Self.thumbnailSide, title + subtitle))
    }

    // MARK: Functions

    public func show(_ spot: SpotIndex, detail: String) {
        titleLabel.text = spot.title
        subtitleLabel.text = detail
        accessibilityLabel = spot.title
        accessibilityValue = detail
        thumbnailView.backgroundColor = spot.kind.tint
        thumbnailView.layer.cornerRadius = 10
        glyphView.image = nil
        if spot.coverKey == nil, spot.coverThumbhash == nil {
            loader.cancel()
            thumbnailView.image = nil
            artView.show(spot.kind)
            artView.isHidden = false
        } else {
            artView.isHidden = true
            let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
            loader.show(key: spot.coverKey, thumbhash: spot.coverThumbhash, size: .pin, scale: scale, in: thumbnailView)
        }
        setNeedsLayout()
    }

    public func show(placeTitle: String, subtitle: String) {
        titleLabel.text = placeTitle
        subtitleLabel.text = subtitle.isEmpty ? nil : subtitle
        accessibilityLabel = placeTitle
        accessibilityValue = subtitle.isEmpty ? nil : subtitle
        loader.cancel()
        thumbnailView.image = nil
        artView.isHidden = true
        thumbnailView.backgroundColor = .tertiarySystemFill
        thumbnailView.layer.cornerRadius = Self.thumbnailSide / 2
        glyphView.tintColor = .secondaryLabel
        glyphView.image = UIImage(systemName: "mappin")
        setNeedsLayout()
    }

    /// Before the row shows something else: stops the cover on its way.
    public func prepareForReuse() {
        loader.cancel()
        thumbnailView.image = nil
        glyphView.image = nil
    }
}
