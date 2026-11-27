import ComponentKit
import PinLayout
import UIKit

/// How points and weeks work, in the explainer sheet: a short title per row ("New spot: 25") and a line under it.
final class StatsExplainerView: UIView {

    // MARK: Static Properties

    private static let rows: [(String, String)] = {
        let strings = ContributeKitStrings.Contribute.Stats.Explainer.self
        return [
            (strings.Spot.title, strings.Spot.message),
            (strings.Photo.title, strings.Photo.message),
            (strings.Video.title, strings.Video.message),
            (strings.Fix.title, strings.Fix.message),
            (strings.Check.title, strings.Check.message),
            (strings.Week.title, strings.Week.message),
        ]
    }()

    // MARK: Properties

    private let labels: [(Label, Label)]

    // MARK: Lifecycle

    override init(frame: CGRect) {
        labels = Self.rows.map { title, message in
            let titleLabel = Label()
            titleLabel.text = title
            titleLabel.font = .preferredFont(forTextStyle: .body, weight: .semibold)
            titleLabel.adjustsFontForContentSizeCategory = true
            titleLabel.numberOfLines = 0
            let messageLabel = Label()
            messageLabel.text = message
            messageLabel.font = .preferredFont(forTextStyle: .subheadline)
            messageLabel.adjustsFontForContentSizeCategory = true
            messageLabel.textColor = .secondaryLabel
            messageLabel.numberOfLines = 0
            return (titleLabel, messageLabel)
        }
        super.init(frame: frame)

        for (title, message) in labels {
            addSubview(title)
            addSubview(message)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        _ = layout(width: bounds.width)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(width: size.width))
    }

    // MARK: Functions

    private func layout(width: CGFloat) -> CGFloat {
        var bottom: CGFloat = 0
        for (index, (title, message)) in labels.enumerated() {
            title.pin
                .top(index == 0 ? 0 : bottom + 14)
                .start()
                .width(width)
                .sizeToFit(.width)
            message.pin
                .below(of: title)
                .start()
                .width(width)
                .marginTop(2)
                .sizeToFit(.width)
            bottom = message.frame.maxY
        }
        return bottom
    }
}
