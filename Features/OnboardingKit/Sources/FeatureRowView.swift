import ComponentKit
import PinLayout
import UIKit

/// One point of a step: a settings-style tile, a bold title and a line under it, read by VoiceOver as one.
final class FeatureRowView: UIView {

    // MARK: Static Properties

    private static let tileSide: CGFloat = 38
    private static let gap: CGFloat = 16

    // MARK: Properties

    private let tileView = UIImageView()
    private let titleLabel = Label()
    private let detailLabel = Label()
    private let symbolName: String
    private let color: UIColor

    // MARK: Lifecycle

    init(symbolName: String, color: UIColor, title: String, detail: String) {
        self.symbolName = symbolName
        self.color = color
        super.init(frame: .zero)

        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .headline, weight: .semibold, design: .rounded)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        detailLabel.text = detail
        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        for view in [tileView, titleLabel, detailLabel] {
            addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityValue = detail
        drawTile()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (self: Self, _) in
            self.drawTile()
        }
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
        CGSize(width: size.width, height: autoSizeThatFits(size) { layout(width: size.width) }.height)
    }

    // MARK: Functions

    private func drawTile() {
        tileView.image = .symbolTile(systemName: symbolName, color: color, side: Self.tileSide, traitCollection: traitCollection)
    }

    private func layout(width: CGFloat) {
        tileView.pin
            .top(2)
            .start(2)
            .size(Self.tileSide)
        let textStart = Self.tileSide + 2 + Self.gap
        titleLabel.pin
            .top()
            .start(textStart)
            .width(width - textStart)
            .sizeToFit(.width)
        detailLabel.pin
            .below(of: titleLabel)
            .start(textStart)
            .width(width - textStart)
            .marginTop(2)
            .sizeToFit(.width)
    }
}
