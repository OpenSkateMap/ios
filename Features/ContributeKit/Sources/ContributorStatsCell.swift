import AccountKit
import ComponentKit
import PinLayout
import UIKit

/// The quiet row above Your Spots: the run on the leading side, the level on the trailing one, a hairline bar to the
/// next level, then what's left to it, rest weeks, an open week or a fresh start, and the curator progress.
final class ContributorStatsCell: UICollectionViewListCell {

    // MARK: Static Properties

    private static let barHeight: CGFloat = 3

    // MARK: Properties

    private let glyphView = UIImageView()
    private let weeksLabel = Label()
    private let levelLabel = Label()
    private let barTrack = UIView()
    private let barFill = UIView()
    private let progressLabel = Label()
    private let noteLabel = Label()
    private let curatorLabel = Label()
    private var row: StatsRow?

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        glyphView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        glyphView.contentMode = .center
        weeksLabel.font = .preferredFont(forTextStyle: .body, weight: .semibold)
        weeksLabel.adjustsFontForContentSizeCategory = true
        weeksLabel.linesAtAccessibilitySizes = 0
        levelLabel.font = .preferredFont(forTextStyle: .body, weight: .semibold)
        levelLabel.adjustsFontForContentSizeCategory = true
        levelLabel.textColor = .secondaryLabel
        barTrack.backgroundColor = .tertiarySystemFill
        barTrack.layer.cornerRadius = Self.barHeight / 2
        barTrack.clipsToBounds = true
        barFill.backgroundColor = .label
        barTrack.addSubview(barFill)
        for label in [progressLabel, noteLabel, curatorLabel] {
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .secondaryLabel
            label.numberOfLines = 0
        }
        for view in [glyphView, weeksLabel, levelLabel, barTrack, progressLabel, noteLabel, curatorLabel] {
            contentView.addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = ContributeKitStrings.Contribute.Stats.A11y.hint
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        _ = layout(width: contentView.bounds.width)
    }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes)
        -> UICollectionViewLayoutAttributes {
        let fitted = attributes.copy() as? UICollectionViewLayoutAttributes ?? attributes
        fitted.size.height = layout(width: attributes.size.width)
        return fitted
    }

    // MARK: Static Functions

    static func weeksText(_ weeks: StatsRow.Weeks) -> String {
        switch weeks {
        case .running(let count, _): ContributeKitStrings.Contribute.Stats.weeksRunning(count)
        case .newWeek: ContributeKitStrings.Contribute.Stats.NewWeek.title
        }
    }

    static func noteText(_ row: StatsRow) -> String? {
        switch row.weeks {
        case .running(let count, false):
            let rest = row.restWeeks > 0 ? ContributeKitStrings.Contribute.Stats.OpenWeek.rest : nil
            let line = [ContributeKitStrings.Contribute.Stats.OpenWeek.message(count), rest].compactMap(\.self)
                .joined(separator: " ")
            return ContributeKitStrings.Contribute.Stats.OpenWeek.title + "\n" + line

        case .newWeek(let best, let total):
            return [
                best > 0 ? ContributeKitStrings.Contribute.Stats.NewWeek.best(best) : nil,
                ContributeKitStrings.Contribute.Stats.NewWeek.total(total),
            ].compactMap(\.self).joined(separator: " ")

        case .running, nil:
            return nil
        }
    }

    // MARK: Functions

    func configure(with row: StatsRow) {
        self.row = row
        let level = row.level.map { ContributeKitStrings.Contribute.Stats.level($0.number) }
        weeksLabel.text = row.weeks.map(Self.weeksText) ?? level
        levelLabel.text = row.weeks == nil ? nil : level
        levelLabel.isHidden = levelLabel.text == nil
        switch row.weeks {
        case .running(_, true):
            glyphView.image = UIImage(systemName: "checkmark.circle.fill")
            glyphView.tintColor = .systemGreen

        case .running(_, false):
            glyphView.image = UIImage(systemName: "circle.dashed")
            glyphView.tintColor = .secondaryLabel

        case .newWeek, nil:
            glyphView.image = nil
        }
        glyphView.isHidden = glyphView.image == nil
        barTrack.isHidden = row.level == nil
        let progress = [
            row.level.map { ContributeKitStrings.Contribute.Stats.toNextLevel($0.toNext, $0.number + 1) },
            row.restWeeks > 0 ? ContributeKitStrings.Contribute.Stats.restWeeks(row.restWeeks) : nil,
        ].compactMap(\.self)
        progressLabel.text = progress.isEmpty ? nil : progress.joined(separator: " · ")
        progressLabel.isHidden = progressLabel.text == nil
        noteLabel.text = Self.noteText(row)
        noteLabel.isHidden = noteLabel.text == nil
        curatorLabel.text = row.curatorProgress.map {
            ContributeKitStrings.Contribute.Stats.curatorProgress($0.city.spotsOnMap, $0.needed, $0.city.cityName)
        }
        curatorLabel.isHidden = curatorLabel.text == nil
        accessibilityLabel = weeksLabel.text
        accessibilityValue = [levelLabel.text, progressLabel.text, noteLabel.text, curatorLabel.text]
            .compactMap(\.self)
            .joined(separator: ", ")
        setNeedsLayout()
    }

    private func layout(width: CGFloat) -> CGFloat {
        let margins = contentView.layoutMargins
        let inner = max(width - margins.left - margins.right, 0)
        let glyphWidth: CGFloat = glyphView.isHidden ? 0 : ceil(glyphView.sizeThatFits(.zero).width) + 8
        let levelWidth = levelLabel.isHidden
            ? 0
            : ceil(levelLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude)).width)
        let stacks = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let weeksWidth = max(inner - glyphWidth - (stacks || levelLabel.isHidden ? 0 : levelWidth + 12), 0)
        let weeksHeight = ceil(weeksLabel.sizeThatFits(CGSize(width: weeksWidth, height: .greatestFiniteMagnitude)).height)
        glyphView.pin
            .top(12)
            .start(margins)
            .width(max(glyphWidth - 8, 0))
            .height(weeksHeight)
        weeksLabel.pin
            .top(12)
            .start(margins)
            .width(weeksWidth)
            .height(weeksHeight)
            .marginStart(glyphWidth)
        var bottom = weeksLabel.frame.maxY
        if !levelLabel.isHidden {
            let levelHeight = ceil(levelLabel.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude)).height)
            if stacks {
                levelLabel.pin
                    .top(bottom + 2)
                    .start(margins)
                    .width(inner)
                    .height(levelHeight)
                bottom = levelLabel.frame.maxY
            } else {
                levelLabel.pin
                    .top(12)
                    .end(margins)
                    .width(levelWidth)
                    .height(levelHeight)
            }
        }
        if !barTrack.isHidden {
            barTrack.pin
                .top(bottom + 8)
                .start(margins)
                .width(inner)
                .height(Self.barHeight)
            barFill.pin
                .top()
                .start()
                .width((inner * (row?.level?.progress ?? 0)).rounded())
                .height(Self.barHeight)
            bottom = barTrack.frame.maxY
        }
        for (label, gap) in [(progressLabel, CGFloat(6)), (noteLabel, 4), (curatorLabel, 4)] where !label.isHidden {
            label.pin
                .top(bottom + gap)
                .start(margins)
                .width(inner)
                .sizeToFit(.width)
            bottom = label.frame.maxY
        }
        return bottom + 12
    }
}
