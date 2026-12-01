import AccountKit
import ComponentKit
import PinLayout
import UIKit

// MARK: - LevelCardController

/// What the level in the navigation bar opens: a small card anchored to it, a popover on iPhone too. The level and how
/// far to the next, the last eight weeks as dots, the run, rest weeks and curator progress, then How It Works, which
/// opens the points sheet over the card.
final class LevelCardController: UIViewController {

    // MARK: Static Properties

    private static let width: CGFloat = 320
    private static let inset: CGFloat = 20
    /// How It Works is a 44 pt row, its own room at the foot.
    private static let bottomInset: CGFloat = 6

    // MARK: Properties

    private let card: LevelCardView
    private let scrollView = UIScrollView().softEdges()

    // MARK: Lifecycle

    init(summary: StatsSummary,
         weeks: WeekDots?,
         from source: any UIPopoverPresentationControllerSourceItem) {
        card = LevelCardView(summary: summary, weeks: weeks)
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .popover
        popoverPresentationController?.sourceItem = source
        popoverPresentationController?.permittedArrowDirections = [.up]
        popoverPresentationController?.delegate = self
        card.onHowItWorks = { [weak self] in
            self?.showExplainer()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        scrollView.alwaysBounceVertical = false
        scrollView.addSubview(card)
        view.addSubview(scrollView)
        fitContent()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: Self, _) in
            controller.fitContent()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        scrollView.pin
            .all()
        let height = card.sizeThatFits(CGSize(width: view.bounds.width - Self.inset * 2, height: .greatestFiniteMagnitude))
            .height
        card.pin
            .top(Self.inset)
            .horizontally(Self.inset)
            .height(height)
        scrollView.contentSize = CGSize(width: view.bounds.width, height: height + Self.inset + Self.bottomInset)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Functions

    /// Over the card: closing it first holds the sheet back until the popover's spring settles, 1.2 s measured.
    private func showExplainer() {
        let strings = ContributeKitStrings.Contribute.Stats.Explainer.self
        let sheet = OptionSheetViewController(
            title: strings.title,
            message: strings.message,
            content: StatsExplainerView(),
            tint: nil,
            confirmTitle: strings.confirm,
        ) { }
        present(sheet, animated: true)
    }

    private func fitContent() {
        let height = card.sizeThatFits(CGSize(width: Self.width - Self.inset * 2, height: .greatestFiniteMagnitude)).height
        preferredContentSize = CGSize(width: Self.width, height: height + Self.inset + Self.bottomInset)
    }
}

// MARK: UIPopoverPresentationControllerDelegate

extension LevelCardController: UIPopoverPresentationControllerDelegate {
    func adaptivePresentationStyle(for _: UIPresentationController, traitCollection _: UITraitCollection)
        -> UIModalPresentationStyle {
        .none
    }
}

// MARK: - LevelCardView

private final class LevelCardView: UIView {

    // MARK: Static Properties

    private static let barHeight: CGFloat = 4

    // MARK: Properties

    var onHowItWorks: (() -> Void)?

    private let progress: Double
    private let titleLabel = Label()
    private let barTrack = UIView()
    private let barFill = UIView()
    private let toNextLabel = Label()
    private let weeksLabel = Label()
    private let dotsView: WeekDotsView?
    private let notes: [Label]
    private let separator = UIView()
    private let howButton = UIButton(configuration: .plain())
    private let chevronView = UIImageView(image: UIImage(systemName: "chevron.forward"))

    // MARK: Lifecycle

    init(summary: StatsSummary, weeks: WeekDots?) {
        progress = summary.level.progress
        dotsView = weeks.map(WeekDotsView.init)
        notes = Self.notes(for: summary).map { text in
            let label = Label()
            label.text = text
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .secondaryLabel
            label.numberOfLines = 0
            return label
        }
        super.init(frame: .zero)

        titleLabel.text = ContributeKitStrings.Contribute.Stats.level(summary.level.number)
        titleLabel.font = .preferredFont(forTextStyle: .title3, weight: .bold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits = .header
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
        separator.backgroundColor = .separator
        var configuration = UIButton.Configuration.plain()
        configuration.title = ContributeKitStrings.Contribute.Stats.Card.howItWorks
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .body)
            return attributes
        }
        howButton.configuration = configuration
        howButton.contentHorizontalAlignment = .leading
        howButton.addAction(UIAction { [weak self] _ in self?.onHowItWorks?() }, for: .primaryActionTriggered)
        chevronView.tintColor = .tertiaryLabel
        chevronView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        chevronView.contentMode = .center
        chevronView.isUserInteractionEnabled = false
        let views: [UIView?] = [titleLabel, barTrack, toNextLabel, weeksLabel, dotsView, separator, howButton, chevronView]
        for view in views.compactMap(\.self) + notes {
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

    private static func weeksText(_ weeks: StatsSummary.Weeks) -> String {
        switch weeks {
        case .running(let count, _): ContributeKitStrings.Contribute.Stats.weeksRunning(count)
        case .newWeek: ContributeKitStrings.Contribute.Stats.NewWeek.title
        }
    }

    /// The best run when it beats the one going, the rest weeks saved, and the way to curating a city.
    private static func notes(for summary: StatsSummary) -> [String] {
        var notes = [String]()
        let running =
            if case .running(let weeks, _) = summary.weeks {
                weeks
            } else {
                0
            }
        if summary.bestRun > running {
            notes.append(ContributeKitStrings.Contribute.Stats.NewWeek.best(summary.bestRun))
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

    // MARK: Functions

    private func layout(width: CGFloat) -> CGFloat {
        titleLabel.pin
            .top()
            .start()
            .width(width)
            .sizeToFit(.width)
        barTrack.pin
            .below(of: titleLabel)
            .start()
            .width(width)
            .height(Self.barHeight)
            .marginTop(12)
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
            weeksLabel.pin
                .top(bottom + 18)
                .start()
                .width(width)
                .sizeToFit(.width)
            bottom = weeksLabel.frame.maxY
        }
        if let dotsView {
            dotsView.pin
                .top(bottom + (weeksLabel.text == nil ? 18 : 8))
                .start()
                .width(width)
                .sizeToFit(.width)
            bottom = dotsView.frame.maxY
        }
        for note in notes {
            note.pin
                .top(bottom + 8)
                .start()
                .width(width)
                .sizeToFit(.width)
            bottom = note.frame.maxY
        }
        separator.pin
            .top(bottom + 18)
            .start()
            .width(width)
            .height(1 / max(traitCollection.displayScale, 1))
        let chevronWidth = ceil(chevronView.sizeThatFits(.zero).width)
        let buttonHeight = max(44, ceil(howButton.sizeThatFits(CGSize(width: width - chevronWidth - 8, height: 0)).height))
        howButton.pin
            .below(of: separator)
            .start()
            .width(width)
            .height(buttonHeight)
            .marginTop(6)
        chevronView.pin
            .vCenter(to: howButton.edge.vCenter)
            .end()
            .width(chevronWidth)
            .height(buttonHeight)
        return howButton.frame.maxY
    }
}

// MARK: - WeekDotsView

/// Eight dots, the oldest at the leading edge: a counted week filled in the brand orange, a rest week half filled, this
/// week dashed while it's open, and a week with nothing sent a quiet grey dot, never a broken streak.
private final class WeekDotsView: UIView {

    // MARK: Static Properties

    private static let pointSize: CGFloat = 15
    private static let side: CGFloat = 20
    private static let spacing: CGFloat = 10

    // MARK: Properties

    private let dots: [UIImageView]

    // MARK: Lifecycle

    init(_ weeks: WeekDots) {
        let configuration = UIImage.SymbolConfiguration(pointSize: Self.pointSize, weight: .regular)
        dots = weeks.weeks.map { week in
            let (name, color): (String, UIColor) =
                switch week {
                case .counted: ("circle.fill", .brand)
                case .rested: ("circle.lefthalf.filled", .brand)
                case .open: ("circle.dashed", .secondaryLabel)
                case .missed: (UIAccessibility.shouldDifferentiateWithoutColor ? "circle" : "circle.fill", .quaternaryLabel)
                }
            let view = UIImageView(image: UIImage(systemName: name, withConfiguration: configuration))
            view.tintColor = color
            view.contentMode = .center
            return view
        }
        super.init(frame: .zero)

        for dot in dots {
            addSubview(dot)
        }
        let strings = ContributeKitStrings.Contribute.Stats.Card.self
        isAccessibilityElement = true
        accessibilityLabel = strings.weeks
        accessibilityValue = weeks.weeks.map { week in
            switch week {
            case .counted: strings.Week.counted
            case .rested: strings.Week.rested
            case .open: strings.Week.open
            case .missed: strings.Week.missed
            }
        }.joined(separator: ", ")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        var start: CGFloat = 0
        for dot in dots {
            dot.pin
                .top()
                .start(start)
                .size(Self.side)
            start += Self.side + Self.spacing
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.side)
    }
}
