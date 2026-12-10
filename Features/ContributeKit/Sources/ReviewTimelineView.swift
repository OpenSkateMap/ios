import ComponentKit
import PinLayout
import UIKit

// MARK: - ReviewTimelineView

/// Where something sent for review is, as three quiet steps down a line: Sent, With the curators (how long they
/// usually take), On the map, or Sent Back once a curator says no. Spot Submitted and Edit Submitted show it, and so
/// does a pending row's sheet.
final class ReviewTimelineView: UIView {

    // MARK: Types

    /// How far along it is.
    enum Stage: Equatable {
        case sending
        case withReviewers
        case approved
        case rejected(reason: String?)
    }

    enum State {
        case done
        case current
        case upcoming
        case declined
    }

    struct Step: Equatable {
        let title: String
        let detail: String?
        let state: State
    }

    // MARK: Static Properties

    private static let markerColumn: CGFloat = 28
    private static let stepSpacing: CGFloat = 18
    private static let lineWidth: CGFloat = 2

    // MARK: Properties

    private let rows: [(marker: UIImageView, title: Label, detail: Label, step: Step)]
    private let lines: [UIView]

    // MARK: Lifecycle

    init(isEdit: Bool, stage: Stage, typicalWait: String?) {
        let strings = ContributeKitStrings.ReviewTimeline.self
        let steps = Self.steps(isEdit: isEdit, stage: stage, typicalWait: typicalWait)
        rows = steps.map { step in
            let marker = UIImageView()
            marker.contentMode = .center
            marker.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
            let title = Label()
            title.text = step.title
            title.adjustsFontForContentSizeCategory = true
            title.numberOfLines = 0
            let detail = Label()
            detail.text = step.detail
            detail.font = .preferredFont(forTextStyle: .subheadline)
            detail.adjustsFontForContentSizeCategory = true
            detail.textColor = .secondaryLabel
            detail.numberOfLines = 0
            detail.isHidden = step.detail == nil
            switch step.state {
            case .done:
                marker.image = UIImage(systemName: "checkmark.circle.fill")
                marker.tintColor = .brand
                title.font = .preferredFont(forTextStyle: .body)
                title.textColor = .label

            case .current:
                marker.image = UIImage(systemName: "circle.inset.filled")
                marker.tintColor = .label
                title.font = .preferredFont(forTextStyle: .body, weight: .semibold)
                title.textColor = .label

            case .upcoming:
                marker.image = UIImage(systemName: "circle")
                marker.tintColor = .tertiaryLabel
                title.font = .preferredFont(forTextStyle: .body)
                title.textColor = .secondaryLabel

            case .declined:
                marker.image = UIImage(systemName: "xmark.circle.fill")
                marker.tintColor = .systemRed
                title.font = .preferredFont(forTextStyle: .body, weight: .semibold)
                title.textColor = .label
            }
            return (marker, title, detail, step)
        }
        lines = steps.dropLast().map { _ in
            let line = UIView()
            line.backgroundColor = .separator
            line.layer.cornerRadius = Self.lineWidth / 2
            return line
        }
        super.init(frame: .zero)

        for view in lines {
            addSubview(view)
        }
        for row in rows {
            addSubview(row.marker)
            addSubview(row.title)
            addSubview(row.detail)
        }
        isAccessibilityElement = false
        accessibilityElements = rows.map { row in
            let element = UIAccessibilityElement(accessibilityContainer: self)
            element.accessibilityLabel = [row.step.title, row.step.detail].compactMap(\.self).joined(separator: ", ")
            element.accessibilityValue =
                switch row.step.state {
                case .done: strings.State.done
                // INVARIANT: Its title already says it was sent back.
                case .declined: nil
                case .current: strings.State.current
                case .upcoming: strings.State.upcoming
                }
            return element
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

    static func steps(isEdit: Bool, stage: Stage, typicalWait: String?) -> [Step] {
        let strings = ContributeKitStrings.ReviewTimeline.self
        let reviewers = isEdit ? strings.withOwner : strings.withCurators
        return switch stage {
        case .sending:
            [
                Step(title: ContributeKitStrings.Contribute.YourSpots.Badge.sending, detail: nil, state: .current),
                Step(title: reviewers, detail: nil, state: .upcoming),
                Step(title: strings.onTheMap, detail: nil, state: .upcoming),
            ]

        case .withReviewers:
            [
                Step(title: strings.sent, detail: nil, state: .done),
                Step(title: reviewers, detail: typicalWait, state: .current),
                Step(title: strings.onTheMap, detail: nil, state: .upcoming),
            ]

        case .approved:
            [
                Step(title: strings.sent, detail: nil, state: .done),
                Step(title: reviewers, detail: nil, state: .done),
                Step(title: strings.onTheMap, detail: nil, state: .done),
            ]

        case .rejected(let reason):
            [
                Step(title: strings.sent, detail: nil, state: .done),
                Step(title: reviewers, detail: nil, state: .done),
                Step(title: ContributeKitStrings.Contribute.YourSpots.Group.sentBack, detail: reason, state: .declined),
            ]
        }
    }

    // MARK: Functions

    private func layout(width: CGFloat) -> CGFloat {
        let column = UIFontMetrics(forTextStyle: .body).scaledValue(for: Self.markerColumn, compatibleWith: traitCollection)
        var top: CGFloat = 0
        for (index, row) in rows.enumerated() {
            row.title.pin
                .top(top)
                .start(column)
                .width(width - column)
                .sizeToFit(.width)
            let firstLine = ceil(row.title.font.lineHeight)
            row.marker.pin
                .top(top)
                .start()
                .width(column - 8)
                .height(firstLine)
            row.detail.pin
                .below(of: row.title)
                .start(column)
                .width(width - column)
                .marginTop(2)
                .sizeToFit(.width)
            let bottom = row.detail.isHidden ? row.title.frame.maxY : row.detail.frame.maxY
            if index < lines.count {
                lines[index].pin
                    .top(row.marker.frame.maxY + 4)
                    .hCenter(to: row.marker.edge.hCenter)
                    .width(Self.lineWidth)
                    .height(bottom + Self.stepSpacing - row.marker.frame.maxY - 8)
            }
            top = bottom + Self.stepSpacing
            if let element = accessibilityElements?[index] as? UIAccessibilityElement {
                element.accessibilityFrameInContainerSpace = CGRect(
                    x: 0,
                    y: row.title.frame.minY,
                    width: width,
                    height: bottom - row.title.frame.minY,
                )
            }
        }
        return max(top - Self.stepSpacing, 0)
    }
}
