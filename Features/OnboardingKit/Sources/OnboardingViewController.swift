import ComponentKit
import PinLayout
import SpotModelKit
public import UIKit

// MARK: - OnboardingViewController

/// The introduction, full screen: the current step's page with Skip above it on every step. Pages slide in from the
/// trailing edge as the last one leaves to the leading edge; with Reduce Motion they crossfade.
public final class OnboardingViewController: UIViewController {

    // MARK: Static Properties

    private static let slideDuration = 0.35

    // MARK: Properties

    private let model: OnboardingModel
    private let skipButton = UIButton(configuration: .plain())
    private var page: OnboardingPageView?
    private var shownStep: OnboardingModel.Step?
    private var action: Task<Void, Never>?
    private var hasFinished = false

    private lazy var welcomeRows = [
        FeatureRowView(
            symbolName: "map.fill",
            color: .systemBlue,
            title: OnboardingKitStrings.Onboarding.Welcome.Find.title,
            detail: OnboardingKitStrings.Onboarding.Welcome.Find.detail,
        ),
        FeatureRowView(
            symbolName: "plus",
            color: .systemOrange,
            title: OnboardingKitStrings.Onboarding.Welcome.Add.title,
            detail: OnboardingKitStrings.Onboarding.Welcome.Add.detail,
        ),
        FeatureRowView(
            symbolName: "checkmark",
            color: .systemGreen,
            title: OnboardingKitStrings.Onboarding.Welcome.Fresh.title,
            detail: OnboardingKitStrings.Onboarding.Welcome.Fresh.detail,
        ),
    ]
    private lazy var shotsRows = [
        FeatureRowView(
            symbolName: "mappin.and.ellipse",
            color: .systemBlue,
            title: OnboardingKitStrings.Onboarding.Shots.Place.title,
            detail: OnboardingKitStrings.Onboarding.Shots.Place.detail,
        ),
        FeatureRowView(
            symbolName: "lock.fill",
            color: .systemGray,
            title: OnboardingKitStrings.Onboarding.Shots.Private.title,
            detail: OnboardingKitStrings.Onboarding.Shots.Private.detail,
        ),
    ]
    private lazy var notificationRows = [
        FeatureRowView(
            symbolName: "checkmark.seal.fill",
            color: .systemGreen,
            title: OnboardingKitStrings.Onboarding.Notifications.Decisions.title,
            detail: OnboardingKitStrings.Onboarding.Notifications.Decisions.detail,
        ),
        FeatureRowView(
            symbolName: "pencil",
            color: .systemOrange,
            title: OnboardingKitStrings.Onboarding.Notifications.Changes.title,
            detail: OnboardingKitStrings.Onboarding.Notifications.Changes.detail,
        ),
        FeatureRowView(
            symbolName: "mappin",
            color: .systemRed,
            title: OnboardingKitStrings.Onboarding.Notifications.Nearby.title,
            detail: OnboardingKitStrings.Onboarding.Notifications.Nearby.detail,
        ),
    ]
    private lazy var agentItems: [UIView] = [
        ServerLinkView(link: OnboardingModel.mcpServerURL?.absoluteString ?? ""),
        Self.noteLabel(OnboardingKitStrings.Onboarding.Agent.hint),
    ]
    private let locationNote = OnboardingViewController.noteLabel("")
    private var spotRows = [ClosestSpot.ID: SpotRowView]()

    // MARK: Lifecycle

    override public func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground
        skipButton.configuration?.title = OnboardingKitStrings.Onboarding.skip
        skipButton.configuration?.baseForegroundColor = .secondaryLabel
        skipButton.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .body, weight: .medium)
            return attributes
        }
        skipButton.addAction(UIAction { [weak self] _ in self?.skip() }, for: .primaryActionTriggered)
        view.addSubview(skipButton)
    }

    override public func updateProperties() {
        super.updateProperties()

        show(model.phase, spots: model.closestSpots)
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        let insets = view.readableInsets(UIEdgeInsets(
            top: 0,
            left: view.safeAreaInsets.left + OnboardingPageView.margin - 12,
            bottom: 0,
            right: view.safeAreaInsets.right + OnboardingPageView.margin - 12,
        ))
        skipButton.pin
            .top(view.pin.safeArea.top)
            .end(insets)
            .height(44)
            .sizeToFit(.height)
        page?.pin
            .below(of: skipButton)
            .horizontally()
            .bottom()
    }

    init(model: OnboardingModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        action?.cancel()
    }

    // MARK: Overrides

    override public func accessibilityPerformEscape() -> Bool {
        skip()
        return true
    }

    // MARK: Static Functions

    private static func noteLabel(_ text: String) -> Label {
        let label = Label()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        return label
    }

    private static func distance(_ meters: Int) -> String {
        Measurement(value: Double(meters), unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }

    // MARK: Functions

    private func show(_ phase: OnboardingModel.Phase, spots: [ClosestSpot]) {
        guard let step = phase.step else {
            close()
            return
        }
        let page: OnboardingPageView
        if step == shownStep, let current = self.page {
            page = current
        } else {
            page = makePage(for: step)
            slide(to: page, forward: shownStep.map { model.index(of: step) > model.index(of: $0) } ?? true)
            shownStep = step
        }
        configure(page, for: phase, spots: spots)
    }

    private func makePage(for step: OnboardingModel.Step) -> OnboardingPageView {
        let page: OnboardingPageView
        switch step {
        case .welcome:
            page = OnboardingPageView(title: OnboardingKitStrings.Onboarding.Welcome.title, subtitle: nil)
            page.setItems(welcomeRows)
            page.setPrimary(OnboardingKitStrings.Onboarding.continue)

        case .location:
            page = OnboardingPageView(
                title: OnboardingKitStrings.Onboarding.Location.title,
                subtitle: OnboardingKitStrings.Onboarding.Location.subtitle,
            )

        case .shots:
            page = OnboardingPageView(
                title: OnboardingKitStrings.Onboarding.Shots.title,
                subtitle: OnboardingKitStrings.Onboarding.Shots.subtitle,
            )
            page.setItems(shotsRows)

        case .agent:
            page = OnboardingPageView(
                title: OnboardingKitStrings.Onboarding.Agent.title,
                subtitle: OnboardingKitStrings.Onboarding.Agent.subtitle,
            )
            page.setItems(agentItems, top: 32, spacing: 12)
            page.setPrimary(OnboardingKitStrings.Onboarding.continue)

        case .notifications:
            page = OnboardingPageView(
                title: OnboardingKitStrings.Onboarding.Notifications.title,
                subtitle: OnboardingKitStrings.Onboarding.Notifications.subtitle,
            )
            page.setItems(notificationRows)
        }
        page.primaryButton.addAction(UIAction { [weak self] _ in self?.primaryTapped() }, for: .primaryActionTriggered)
        page.secondaryButton.addAction(UIAction { [weak self] _ in self?.run { await $0.next() } }, for: .primaryActionTriggered)
        return page
    }

    private func configure(_ page: OnboardingPageView, for phase: OnboardingModel.Phase, spots: [ClosestSpot]) {
        switch phase {
        case .location(let location):
            configureLocation(page, location, spots: spots)

        case .shots(let canAsk):
            page.setPrimary(canAsk ? OnboardingKitStrings.Onboarding.Shots.find : OnboardingKitStrings.Onboarding.continue)
            page.setSecondary(canAsk ? OnboardingKitStrings.Onboarding.notNow : nil)

        case .notifications(let canAsk):
            page.setPrimary(canAsk
                ? OnboardingKitStrings.Onboarding.Notifications.turnOn
                : OnboardingKitStrings.Onboarding.Notifications.start)
            page.setSecondary(canAsk ? OnboardingKitStrings.Onboarding.notNow : nil)

        case .welcome, .agent, .finished:
            break
        }
    }

    private func configureLocation(_ page: OnboardingPageView, _ location: OnboardingModel.LocationStep, spots: [ClosestSpot]) {
        switch location {
        case .notAsked, .locating:
            page.setPrimary(OnboardingKitStrings.Onboarding.Location.allow, isBusy: location == .locating)
            page.setSecondary(OnboardingKitStrings.Onboarding.notNow)
            page.setItems([])

        case .located:
            page.setPrimary(OnboardingKitStrings.Onboarding.continue)
            page.setSecondary(nil)
            if spots.isEmpty {
                locationNote.text = OnboardingKitStrings.Onboarding.Location.empty
                page.setItems([locationNote], top: 32)
            } else {
                page.setItems(spots.map(spotRow(for:)), top: 32, spacing: 16)
            }

        case .denied, .unavailable:
            page.setPrimary(OnboardingKitStrings.Onboarding.continue)
            page.setSecondary(nil)
            locationNote.text = location == .denied
                ? OnboardingKitStrings.Onboarding.Location.off
                : OnboardingKitStrings.Onboarding.Location.unavailable
            page.setItems([locationNote], top: 32)
        }
    }

    private func spotRow(for spot: ClosestSpot) -> SpotRowView {
        let row = spotRows[spot.id] ?? SpotRowView()
        spotRows[spot.id] = row
        row.show(spot.spot, detail: [Self.distance(spot.distanceMeters), spot.spot.kind.title].joined(separator: " · "))
        return row
    }

    private func slide(to newPage: OnboardingPageView, forward: Bool) {
        let oldPage = page
        page = newPage
        view.insertSubview(newPage, belowSubview: skipButton)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        UIAccessibility.post(notification: .screenChanged, argument: newPage)
        guard let oldPage else {
            newPage.playEntrance()
            return
        }
        let moves = !UIAccessibility.isReduceMotionEnabled
        let distance = view.bounds.width * (forward ? 1 : -1) * (view.effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? -1
            : 1)
        newPage.alpha = 0
        if moves {
            newPage.transform = CGAffineTransform(translationX: distance, y: 0)
        }
        UIView.animate(springDuration: Self.slideDuration, bounce: 0) {
            newPage.alpha = 1
            newPage.transform = .identity
            oldPage.alpha = 0
            if moves {
                oldPage.transform = CGAffineTransform(translationX: -distance, y: 0)
            }
        } completion: { _ in
            oldPage.removeFromSuperview()
        }
        newPage.playEntrance()
    }

    private func primaryTapped() {
        switch model.phase {
        case .location(.notAsked):
            run { await $0.allowLocation() }
        case .shots(canAsk: true):
            run { await $0.findMyShots() }
        case .notifications(canAsk: true):
            run { await $0.turnOnNotifications() }
        case .notifications(canAsk: false):
            model.finish()
        default:
            run { await $0.next() }
        }
    }

    /// One step's work at a time: a tap while one runs is dropped.
    private func run(_ work: @escaping (OnboardingModel) async -> Void) {
        guard action == nil else {
            return
        }
        action = Task { [weak self, model] in
            await work(model)
            self?.action = nil
        }
    }

    private func skip() {
        action?.cancel()
        action = nil
        model.finish()
    }

    private func close() {
        guard !hasFinished else {
            return
        }
        hasFinished = true
        dismiss(animated: true)
    }
}

extension OnboardingViewController {
    /// After the first sign-in on this device: full screen, until it's finished or skipped.
    public static func presentIfNeeded(over presenter: UIViewController, store: OnboardingStore) {
        guard !store.isWelcomeSeen(), presenter.presentedViewController == nil else {
            return
        }
        presenter.present(make(store: store), animated: true)
    }

    /// The steps from the start, whatever was answered before, full screen: also Settings' Replay Introduction.
    public static func make(store: OnboardingStore) -> OnboardingViewController {
        let introduction = OnboardingViewController(model: OnboardingModel(store: store))
        introduction.modalPresentationStyle = .fullScreen
        return introduction
    }
}
