import ComponentKit
import ImageKit
import PinLayout
import UIKit

/// One page of the cover card: the photo, a clip's play glyph and the pending badge.
final class CoverSlotView: UIView {

    // MARK: Static Properties

    private static let playGlyphSize: CGFloat = 36
    private static let badgeInset: CGFloat = 12

    // MARK: Properties

    let imageView = UIImageView()

    private let loader = PhotoLoader()
    private let playGlyph = ClipPlayGlyphView()
    private let pendingBadge = BadgeLabel()

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .sheetSecondaryFill
        clipsToBounds = true
        layer.cornerRadius = SpotPageView.cardCornerRadius
        layer.cornerCurve = .continuous
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = SpotPageView.cardCornerRadius
        imageView.layer.cornerCurve = .continuous
        playGlyph.isHidden = true
        imageView.addSubview(playGlyph)
        addSubview(imageView)
        pendingBadge.text = SpotDetailKitStrings.Spot.Cover.pending
        pendingBadge.font = .preferredFont(forTextStyle: .caption1, weight: .semibold)
        pendingBadge.adjustsFontForContentSizeCategory = true
        pendingBadge.numberOfLines = 2
        pendingBadge.textColor = .white
        pendingBadge.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        pendingBadge.clipsToBounds = true
        pendingBadge.isAccessibilityElement = false
        pendingBadge.isHidden = true
        addSubview(pendingBadge)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        imageView.pin
            .all()
        playGlyph.pin
            .center()
            .size(Self.playGlyphSize)
        guard !pendingBadge.isHidden else {
            return
        }
        let badgeWidth = max(bounds.width - Self.badgeInset * 2, 0)
        let size = pendingBadge.sizeThatFits(CGSize(width: badgeWidth, height: .greatestFiniteMagnitude))
        pendingBadge.pin
            .top(Self.badgeInset)
            .start(Self.badgeInset)
            .width(min(ceil(size.width), badgeWidth))
            .height(ceil(size.height))
    }

    // MARK: Functions

    func show(_ page: GalleryPhoto) {
        if pendingBadge.isHidden == page.isPending {
            pendingBadge.isHidden = !page.isPending
            setNeedsLayout()
        }
    }

    func showsPlayGlyph(_ shows: Bool) {
        playGlyph.isHidden = !shows
    }

    func load(_ page: GalleryPhoto, scale: CGFloat) {
        loader.show(key: page.key, thumbhash: page.thumbhash, size: .card, scale: scale, in: imageView)
    }
}
