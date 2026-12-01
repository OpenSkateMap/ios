import ComponentKit
import PinLayout
import UIKit

/// How points and weeks work: what earns points, each with its number on the trailing side, then one line on how much of
/// each counts per spot and one on weeks. Where the person stands is the level card's, not this sheet's.
final class StatsExplainerView: UIView {

    // MARK: Static Properties

    private static let rowSpacing: CGFloat = 12
    private static let columnSpacing: CGFloat = 16

    private static let rows: [(name: String, points: String)] = {
        let strings = ContributeKitStrings.Contribute.Stats.Explainer.self
        return [
            (strings.spot, ContributionPoints.newSpot.formatted()),
            (strings.photo, ContributionPoints.photo.formatted()),
            (strings.firstPhotos, ContributionPoints.firstPhotos.formatted(.number.sign(strategy: .always()))),
            (strings.video, ContributionPoints.video.formatted()),
            (strings.fix, ContributionPoints.fix.formatted()),
            (strings.check, ContributionPoints.check.formatted()),
        ]
    }()

    // MARK: Properties

    private let rows: [(name: Label, points: Label)]
    private let separator = UIView()
    private let limitsLabel = StatsExplainerView.footnote(ContributeKitStrings.Contribute.Stats.Explainer.limits)
    private let weekLabel = StatsExplainerView.footnote(ContributeKitStrings.Contribute.Stats.Explainer.week)

    // MARK: Lifecycle

    init() {
        rows = Self.rows.map { name, points in
            let nameLabel = Label()
            nameLabel.text = name
            nameLabel.font = .preferredFont(forTextStyle: .body)
            nameLabel.adjustsFontForContentSizeCategory = true
            nameLabel.numberOfLines = 0
            // The row is one element: "New spot, 25".
            nameLabel.accessibilityLabel = "\(name), \(points)"
            let pointsLabel = Label()
            pointsLabel.text = points
            pointsLabel.font = UIFontMetrics(forTextStyle: .body).scaledFont(
                for: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .semibold)
            )
            pointsLabel.adjustsFontForContentSizeCategory = true
            pointsLabel.isAccessibilityElement = false
            return (nameLabel, pointsLabel)
        }
        super.init(frame: .zero)

        separator.backgroundColor = .separator
        for (name, points) in rows {
            addSubview(name)
            addSubview(points)
        }
        for view in [separator, limitsLabel, weekLabel] {
            addSubview(view)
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

    // MARK: Static Functions

    private static func footnote(_ text: String) -> Label {
        let label = Label()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        return label
    }

    // MARK: Functions

    private func layout(width: CGFloat) -> CGFloat {
        // One column for the numbers, as wide as the widest, so they line up down the trailing edge.
        let pointsWidth = rows.map { ceil($0.points.sizeThatFits(.zero).width) }.max() ?? 0
        var bottom: CGFloat = 0
        for (index, (name, points)) in rows.enumerated() {
            name.pin
                .top(index == 0 ? 0 : bottom + Self.rowSpacing)
                .start()
                .width(width - pointsWidth - Self.columnSpacing)
                .sizeToFit(.width)
            points.pin
                .top(name.frame.minY)
                .end()
                .sizeToFit()
            bottom = max(name.frame.maxY, points.frame.maxY)
        }
        separator.pin
            .top(bottom + 18)
            .start()
            .width(width)
            .height(1 / max(traitCollection.displayScale, 1))
        limitsLabel.pin
            .below(of: separator)
            .start()
            .width(width)
            .marginTop(16)
            .sizeToFit(.width)
        weekLabel.pin
            .below(of: limitsLabel)
            .start()
            .width(width)
            .marginTop(8)
            .sizeToFit(.width)
        return weekLabel.frame.maxY
    }
}
