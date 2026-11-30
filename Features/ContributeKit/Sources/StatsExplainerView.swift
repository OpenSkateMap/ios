import AccountKit
import ComponentKit
import PinLayout
import UIKit

/// The level's sheet: how far to the next level on a bar, the run of weeks (or a fresh start), rest weeks and curator
/// progress, then how points and weeks work, a short title per row ("New spot: 25") and a line under it.
final class StatsExplainerView: UIView {

    // MARK: Static Properties

    private static let barHeight: CGFloat = 4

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

    private let progress: Double
    private let barTrack = UIView()
    private let barFill = UIView()
    private let toNextLabel = Label()
    private let glyphView = UIImageView()
    private let weeksLabel = Label()
    private let notes: [Label]
    private let separator = UIView()
    private let labels: [(Label, Label)]

    // MARK: Lifecycle

    init(summary: StatsSummary) {
        progress = summary.level.progress
        notes = Self.notes(for: summary).map { Self.secondaryLabel($0) }
        labels = Self.rows.map { title, message in
            let titleLabel = Label()
            titleLabel.text = title
            titleLabel.font = .preferredFont(forTextStyle: .body, weight: .semibold)
            titleLabel.adjustsFontForContentSizeCategory = true
            titleLabel.numberOfLines = 0
            return (titleLabel, Self.secondaryLabel(message))
        }
        super.init(frame: .zero)

        barTrack.backgroundColor = .tertiarySystemFill
        barTrack.layer.cornerRadius = Self.barHeight / 2
        barTrack.clipsToBounds = true
        barFill.backgroundColor = .brand
        barTrack.addSubview(barFill)
        toNextLabel.text = ContributeKitStrings.Contribute.Stats.toNextLevel(summary.level.toNext, summary.level.number + 1)
        toNextLabel.font = .preferredFont(forTextStyle: .subheadline)
        toNextLabel.adjustsFontForContentSizeCategory = true
        toNextLabel.textColor = .secondaryLabel
        toNextLabel.numberOfLines = 0
        weeksLabel.text = summary.weeks.map(Self.weeksText)
        weeksLabel.font = .preferredFont(forTextStyle: .body, weight: .semibold)
        weeksLabel.adjustsFontForContentSizeCategory = true
        weeksLabel.numberOfLines = 0
        glyphView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        glyphView.contentMode = .center
        switch summary.weeks {
        case .running(_, true):
            glyphView.image = UIImage(systemName: "checkmark.circle.fill")
            glyphView.tintColor = .systemGreen

        case .running(_, false):
            glyphView.image = UIImage(systemName: "circle.dashed")
            glyphView.tintColor = .secondaryLabel

        case .newWeek, nil:
            glyphView.image = nil
        }
        separator.backgroundColor = .separator
        for view in [barTrack, toNextLabel, glyphView, weeksLabel, separator] + notes {
            addSubview(view)
        }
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

    // MARK: Static Functions

    static func weeksText(_ weeks: StatsSummary.Weeks) -> String {
        switch weeks {
        case .running(let count, _): ContributeKitStrings.Contribute.Stats.weeksRunning(count)
        case .newWeek: ContributeKitStrings.Contribute.Stats.NewWeek.title
        }
    }

    /// Under the run: an open week or a fresh start, the rest weeks saved, and the way to curating a city.
    static func notes(for summary: StatsSummary) -> [String] {
        var notes = [String]()
        switch summary.weeks {
        case .running(let count, false):
            let rest = summary.restWeeks > 0 ? ContributeKitStrings.Contribute.Stats.OpenWeek.rest : nil
            notes.append(ContributeKitStrings.Contribute.Stats.OpenWeek.title + "\n" + [
                ContributeKitStrings.Contribute.Stats.OpenWeek.message(count),
                rest,
            ].compactMap(\.self).joined(separator: " "))

        case .newWeek(let best, let total):
            notes.append([
                best > 0 ? ContributeKitStrings.Contribute.Stats.NewWeek.best(best) : nil,
                ContributeKitStrings.Contribute.Stats.NewWeek.total(total),
            ].compactMap(\.self).joined(separator: " "))

        case .running, nil:
            break
        }
        if summary.restWeeks > 0 {
            notes.append(ContributeKitStrings.Contribute.Stats.restWeeks(summary.restWeeks))
        }
        if let curator = summary.curatorProgress {
            notes.append(ContributeKitStrings.Contribute.Stats.curatorProgress(
                curator.city.spotsOnMap,
                curator.needed,
                curator.city.cityName,
            ))
        }
        return notes
    }

    private static func secondaryLabel(_ text: String) -> Label {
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
        barTrack.pin
            .top()
            .start()
            .width(width)
            .height(Self.barHeight)
        barFill.pin
            .top()
            .bottom()
            .start()
            .width(width * progress)
        toNextLabel.pin
            .below(of: barTrack)
            .start()
            .width(width)
            .marginTop(8)
            .sizeToFit(.width)
        var bottom = toNextLabel.frame.maxY
        if weeksLabel.text != nil {
            let glyphWidth: CGFloat = glyphView.image == nil ? 0 : ceil(glyphView.sizeThatFits(.zero).width) + 8
            let weeksHeight = ceil(weeksLabel.sizeThatFits(CGSize(width: width - glyphWidth, height: .greatestFiniteMagnitude))
                .height)
            glyphView.pin
                .top(bottom + 18)
                .start()
                .width(max(glyphWidth - 8, 0))
                .height(weeksHeight)
            weeksLabel.pin
                .top(bottom + 18)
                .start(glyphWidth)
                .width(width - glyphWidth)
                .height(weeksHeight)
            bottom = weeksLabel.frame.maxY
        }
        for (index, note) in notes.enumerated() {
            note.pin
                .top(bottom + (index == 0 && weeksLabel.text == nil ? 18 : 4))
                .start()
                .width(width)
                .sizeToFit(.width)
            bottom = note.frame.maxY
        }
        separator.pin
            .top(bottom + 20)
            .start()
            .width(width)
            .height(1 / max(traitCollection.displayScale, 1))
        bottom = separator.frame.maxY + 20
        for (index, (title, message)) in labels.enumerated() {
            title.pin
                .top(index == 0 ? bottom : bottom + 14)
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
