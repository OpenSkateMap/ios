import AccountKit
import AppLinkKit
import ComponentKit
import ContributionsKit
import FactoryKit
import LibraryMatchKit
import PinLayout
import SpotModelKit
public import UIKit

// MARK: - ContributeViewController

public final class ContributeViewController: UIViewController {

    // MARK: Types

    private typealias Section = ContributeContent.Section
    private typealias Item = ContributeContent.Item

    /// The sideways rows' card sizes, measured once per content, width, text size and Bold Text.
    private struct CardSizes {
        let containerWidth: CGFloat
        let category: UIContentSizeCategory
        let legibilityWeight: UILegibilityWeight
        let nearYou: CGSize
        let matches: CGSize
    }

    // MARK: Static Properties

    /// Sections that are a single card or row, without a header; From Your Photos' note sits under its cards.
    private static let headerless: Set<Section> = [.check, .hero, .starter, .curator, .photos]

    /// Even, so a header's trailing accessory centres on its title; `sectionSpacing` makes the gaps.
    private static let sectionHeaderMargins = (top: CGFloat(10), bottom: CGFloat(10))
    private static let sectionSpacing: CGFloat = 14
    private static let cardSpacing: CGFloat = 10

    // MARK: Computed Properties

    /// On screen with nothing presented over it.
    private var isUnobstructed: Bool {
        guard let window = viewIfLoaded?.window else {
            return false
        }
        return presentedViewController == nil && window.rootViewController?.presentedViewController == nil
    }

    /// A notice is seen: unobstructed, in an active scene.
    private var canPresent: Bool {
        isUnobstructed && view.window?.windowScene?.activationState == .foregroundActive
    }

    // MARK: Properties

    private let model = ContributeModel()
    private let photos = FromYourPhotosModel()
    @Injected(\.appLinkOpener) private var links
    /// Lazy: the app binds it after the tabs are made.
    @LazyInjected(\.spotEditOpener) private var openSpotEdit
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout()).softEdges()
    private lazy var refreshControl = PullToRefreshControl { [weak self] in
        await self?.model.refresh() == false ? YourSpotRows.showRefreshFailure : nil
    }

    private lazy var spotRows = YourSpotRows(
        model: model,
        host: self,
        showsBadge: { _ in true },
        spot: { [weak self] id in
            guard case .spot(let spot) = self?.content.rows[.spot(id)] else {
                return nil
            }
            return spot
        },
    )

    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>?
    private var content = ContributeContent(
        spots: [],
        nearYou: NearYou(),
        atSpot: nil,
        starterSteps: nil,
        curatorCard: nil,
        isCurator: false,
        isAdmin: false,
        showsReviewQueue: false,
        reviewWaiting: nil,
        summary: ContributeModel.Summary(),
        photos: .hidden,
    )
    private var cardSizes: CardSizes?
    /// The refreshes each appearance starts; the next appearance replaces them.
    private var appearing: Task<Void, Never>?
    private var celebrating: Task<Void, Never>?
    private var watchingBackground: Task<Void, Never>?
    private var watchingActive: Task<Void, Never>?
    /// The level in the navigation bar, once there's a summary to show.
    private var levelItem: LevelBarItemView?

    // MARK: Lifecycle

    public init() {
        super.init(nibName: nil, bundle: nil)

        title = ContributeKitStrings.Contribute.title
        navigationItem.largeTitleDisplayMode = .inline
    }

    override public func viewDidLoad() {
        super.viewDidLoad()

        setupViews()
        dataSource = makeDataSource()
        model.startStats()
        watchingBackground = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification) {
                self?.model.startForegroundSession()
            }
        }
        watchingActive = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                self?.showWhatWaited()
            }
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            guard let dataSource = self.dataSource else {
                return
            }
            var snapshot = dataSource.snapshot()
            guard snapshot.sectionIdentifiers.contains(.ways) else {
                return
            }
            snapshot.reconfigureItems(snapshot.itemIdentifiers(inSection: .ways))
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        appearing?.cancel()
        appearing = Task { [model, photos] in
            async let queue: Void = model.loadReviewQueue()
            async let matches: Void = photos.refresh()
            await model.loadNearYou()
            await model.findSpotHere()
            await queue
            await matches
        }
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        showWhatWaited()

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-OSMConfetti") {
            let hero = dataSource?.indexPath(for: .hero).flatMap { collectionView.cellForItem(at: $0) as? ContributeHeroCell }
            ConfettiView.burst(from: hero?.hero ?? view)
        }
        #endif
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        collectionView.pin
            .all()
    }

    override public func updateProperties() {
        super.updateProperties()

        let content = ContributeContent(model: model, photos: photos)
        navigationItem.subtitle = content.summaryText
        showLevel(model.statsSummary)
        apply(content)
        celebrateIfNeeded()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        appearing?.cancel()
        celebrating?.cancel()
        watchingBackground?.cancel()
        watchingActive?.cancel()
    }

    // MARK: Overrides

    /// Whatever it presents, a celebration or a level change that waited for it to close shows once it does.
    override public func present(_ viewController: UIViewController,
                                 animated: Bool,
                                 completion: (() -> Void)? = nil) {
        super.present(viewController, animated: animated) { [weak self, weak viewController] in
            viewController?.view.addSubview(DismissalSentinel { [weak self] in self?.showWhatWaited() })
            completion?()
        }
    }

    // MARK: Static Functions

    /// Cards widen with the text size and take the tallest one's measured height: a sideways row keeps estimates.
    private static func cardRow(size card: CGSize) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .absolute(card.width), heightDimension: .absolute(card.height))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
        section.interGroupSpacing = cardSpacing
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
        section.boundarySupplementaryItems = [
            NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(56)),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top,
            )
        ]
        return section
    }

    // MARK: Functions

    public func showReviewQueue() {
        navigationController?.popToRootViewController(animated: false)
        navigationController?.pushViewController(ReviewQueueViewController(), animated: true)
    }

    private func setupViews() {
        view.backgroundColor = .systemBackground
        collectionView.backgroundColor = .systemBackground
        collectionView.delegate = self
        collectionView.alwaysBounceVertical = true
        collectionView.refreshControl = refreshControl
        view.addSubview(collectionView)
    }

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.interSectionSpacing = Self.sectionSpacing
        return UICollectionViewCompositionalLayout
            .readable(configuration: configuration) { [weak self] sectionIndex, environment in
                let section = self?.dataSource?.sectionIdentifier(for: sectionIndex) ?? .yourSpots
                if let self, section == .photoMatches {
                    return Self.cardRow(size: cardSizes(for: environment).matches)
                }
                if let self, section == .nearYou, !content.nearYouSpots.isEmpty {
                    return Self.cardRow(size: cardSizes(for: environment).nearYou)
                }
                var configuration = UICollectionLayoutListConfiguration(appearance: section == .ways ? .insetGrouped : .plain)
                configuration.headerMode = Self.headerless.contains(section) ? .none : .supplementary
                configuration.headerTopPadding = 0
                configuration.showsSeparators = section == .ways
                configuration.backgroundColor = .systemBackground
                configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                    guard case .spot(let id) = self?.dataSource?.itemIdentifier(for: indexPath) else {
                        return nil
                    }
                    return self?.spotRows.swipeActions(for: id)
                }
                let layoutSection = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
                if environment.traitCollection.prefersVerticalBar, Self.headerless.contains(section) {
                    layoutSection.contentInsetsReference = .safeArea
                }
                layoutSection.contentInsets.top = 0
                layoutSection.contentInsets.bottom = 0
                return layoutSection
            }
    }

    /// Measured again only when the cards, the width, the text size or Bold Text change.
    private func cardSizes(for environment: any NSCollectionLayoutEnvironment) -> CardSizes {
        let traits = environment.traitCollection
        let containerWidth = environment.container.effectiveContentSize.width
        if let cardSizes,
           cardSizes.containerWidth == containerWidth,
           cardSizes.category == traits.preferredContentSizeCategory,
           cardSizes.legibilityWeight == traits.legibilityWeight {
            return cardSizes
        }
        let metrics = UIFontMetrics(forTextStyle: .body)
        let nearYouWidth = min(metrics.scaledValue(for: NearYouCell.width, compatibleWith: traits), containerWidth - 64)
        let matchWidth = min(metrics.scaledValue(for: LibraryMatchCell.width, compatibleWith: traits), containerWidth - 64)
        let sizes = CardSizes(
            containerWidth: containerWidth,
            category: traits.preferredContentSizeCategory,
            legibilityWeight: traits.legibilityWeight,
            nearYou: CGSize(
                width: nearYouWidth,
                height: NearYouCell.height(fitting: content.nearYouSpots, width: nearYouWidth, traits: traits),
            ),
            matches: CGSize(
                width: matchWidth,
                height: LibraryMatchCell.height(fitting: content.matchCards, width: matchWidth, traits: traits),
            ),
        )
        cardSizes = sizes
        return sizes
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let heroCell = UICollectionView.CellRegistration<ContributeHeroCell, Item> { [weak self] cell, _, item in
            guard case .hero(let hero) = self?.content.rows[item] else {
                return
            }
            cell.hero.show(hero)
            cell.hero.onAddSpot = { [weak self] in self?.spotRows.startNewSpot() }
        }
        let spotCell = spotRows.registration
        let nearYouCell = UICollectionView.CellRegistration<NearYouCell, Item> { [weak self] cell, _, item in
            guard case .nearYou(let spot) = self?.content.rows[item] else {
                return
            }
            cell.configure(with: spot)
            cell.onAddPhotos = { [weak self] in self?.openSpotEdit?(spot.id) }
        }
        let matchCell = UICollectionView.CellRegistration<LibraryMatchCell, Item> { [weak self] cell, _, item in
            guard case .libraryMatch(let card) = self?.content.rows[item] else {
                return
            }
            let id = card.id
            cell.configure(with: card)
            cell.onPreview = { [weak self] assetID in self?.preview(id, assetID: assetID) }
            cell.onAdd = { [weak self] assetID in self?.openSpotEdit?(card.match.spotID, libraryPhotoIDs: [assetID]) }
            cell.onSkip = { [weak self] assetID in Task { await self?.photos.skip(id, assetID: assetID) } }
        }
        let noteCell = UICollectionView.CellRegistration<LibraryNoteCell, Item> { [weak self] cell, _, _ in
            cell.onChange = { [weak self] in
                guard let self else {
                    return
                }
                Task { await self.photos.editSharedPhotos(from: self) }
            }
        }
        let wayCell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            var content = UIListContentConfiguration.subtitleCell()
            switch self?.content.rows[item] {
            case .reviewQueue(let title, let subtitle):
                content.image = .symbolTile(
                    systemName: "checkmark.seal.fill",
                    color: .systemGreen,
                    traitCollection: cell.traitCollection,
                )
                content.text = title
                content.secondaryText = subtitle

            case .curatorApplications:
                content.image = .symbolTile(
                    systemName: "person.badge.shield.checkmark.fill",
                    color: .systemIndigo,
                    traitCollection: cell.traitCollection,
                )
                content.text = ContributeKitStrings.Contribute.CuratorApplications.title

            default:
                return
            }
            content.textProperties.font = .preferredFont(forTextStyle: .body, weight: .semibold)
            content.secondaryTextProperties.color = .secondaryLabel
            content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
            content.imageToTextPadding = 14
            cell.contentConfiguration = content
            cell.accessibilityUserInputLabels = content.text.map { [$0] }
            var background = UIBackgroundConfiguration.listCell()
            background.backgroundColor = .secondarySystemBackground
            cell.backgroundConfiguration = background
            cell.accessories = [.disclosureIndicator()]
        }
        let emptyCell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { cell, _, item in
            var content = UIListContentConfiguration.cell()
            content.text = item == .noNearYou
                ? ContributeKitStrings.Contribute.NearYou.empty
                : ContributeKitStrings.Contribute.YourSpots.empty
            content.textProperties.color = .secondaryLabel
            content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
            cell.contentConfiguration = content
            cell.backgroundConfiguration = .clear()
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            let section = self?.dataSource?.sectionIdentifier(for: indexPath.section)
            let isInset = section == .ways || section == .photoMatches
                || (section == .nearYou && self?.content.nearYouSpots.isEmpty == false)
            var content = UIListContentConfiguration.header()
            content.text =
                switch section {
                case .nearYou: ContributeKitStrings.Contribute.NearYou.header
                case .photoMatches: ContributeKitStrings.Contribute.FromYourPhotos.header
                case .ways: ContributeKitStrings.Contribute.Ways.header
                default: ContributeKitStrings.Contribute.YourSpots.header
                }
            content.textProperties.font = .preferredFont(forTextStyle: .title3, weight: .bold)
            content.textProperties.color = .label
            content.textProperties.transform = .none
            content.axesPreservingSuperviewLayoutMargins = isInset ? [] : .horizontal
            content.directionalLayoutMargins.top = Self.sectionHeaderMargins.top
            content.directionalLayoutMargins.bottom = Self.sectionHeaderMargins.bottom
            if isInset {
                content.directionalLayoutMargins.leading = 0
                content.directionalLayoutMargins.trailing = 0
            }
            header.contentConfiguration = content
            header.accessories = self?.headerAccessories(for: section) ?? []
        }
        let curatorCell = UICollectionView.CellRegistration<ContributeCardCell, Item> { [weak self] cell, _, item in
            guard case .curatorInvite(let content) = self?.content.rows[item] else {
                return
            }
            let invite = cell.content { CuratorInviteView() }
            invite.configure(with: content)
            invite.onApply = { [weak self] in self?.applyToCurate() }
        }
        let starterCell = UICollectionView.CellRegistration<ContributeCardCell, Item> { [weak self] cell, _, item in
            guard case .starter(let done) = self?.content.rows[item] else {
                return
            }
            let starter = cell.content { StarterView() }
            starter.configure(done: done)
            starter.onStep = { [weak self] step in self?.start(step) }
        }
        let checkCell = UICollectionView.CellRegistration<ContributeCardCell, Item> { [weak self] cell, _, item in
            guard let self, case .check(let here) = content.rows[item] else {
                return
            }
            let check = cell.content { SpotCheckView() }
            check.setTitle(ContributeKitStrings.Contribute.Check.title(here.spot.title))
            check.send = { [model] answer in try await model.check(answer, at: here) }
        }
        let dataSource = UICollectionViewDiffableDataSource<
            Section,
            Item,
        >(collectionView: collectionView) { view, indexPath, item in
            switch item {
            case .nearYou: view.dequeueConfiguredReusableCell(using: nearYouCell, for: indexPath, item: item)

            case .libraryMatch: view.dequeueConfiguredReusableCell(using: matchCell, for: indexPath, item: item)

            case .photosNote: view.dequeueConfiguredReusableCell(using: noteCell, for: indexPath, item: item)

            case .noNearYou, .noSpots: view.dequeueConfiguredReusableCell(using: emptyCell, for: indexPath, item: item)

            case .hero: view.dequeueConfiguredReusableCell(using: heroCell, for: indexPath, item: item)

            case .reviewQueue, .curatorApplications: view.dequeueConfiguredReusableCell(
                    using: wayCell,
                    for: indexPath,
                    item: item,
                )

            case .check: view.dequeueConfiguredReusableCell(using: checkCell, for: indexPath, item: item)

            case .starter: view.dequeueConfiguredReusableCell(using: starterCell, for: indexPath, item: item)

            case .curatorInvite: view.dequeueConfiguredReusableCell(using: curatorCell, for: indexPath, item: item)

            case .spot(let id): view.dequeueConfiguredReusableCell(using: spotCell, for: indexPath, item: id)
            }
        }
        dataSource.supplementaryViewProvider = { view, _, indexPath in
            view.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func apply(_ content: ContributeContent) {
        guard content != self.content || dataSource?.snapshot().numberOfItems == 0 else {
            return
        }
        let old = self.content
        self.content = content
        if content.nearYouSpots != old.nearYouSpots || content.matchCards != old.matchCards {
            cardSizes = nil
        }
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        for block in content.sections {
            snapshot.appendSections([block.section])
            snapshot.appendItems(block.items)
        }
        snapshot.reconfigureItems(content.changedItems(since: old, shown: Set(snapshot.itemIdentifiers)))
        // WORKAROUND: The empty state lays Near You out as a list, whose header keeps the margins a rail's insets gave it.
        if content.headersChanged(since: old), let current = dataSource?.snapshot() {
            let kept = Set(current.sectionIdentifiers).intersection(snapshot.sectionIdentifiers)
            snapshot.reloadSections([Section.nearYou, .yourSpots].filter(kept.contains))
        }
        let isFirstApply = dataSource?.snapshot().numberOfItems == 0
        dataSource?.apply(snapshot, animatingDifferences: !isFirstApply)
    }

    private func headerAccessories(for section: Section?) -> [UICellAccessory] {
        switch section {
        case .nearYou:
            guard let city = content.cityName else {
                return []
            }
            return [.label(
                text: city,
                options: .init(tintColor: .secondaryLabel, font: .preferredFont(forTextStyle: .subheadline)),
            )]

        case .yourSpots where content.hasMoreSpots:
            var configuration = UIButton.Configuration.plain()
            configuration.title = ContributeKitStrings.Contribute.YourSpots.seeAll
            configuration.contentInsets = .zero
            configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var attributes = attributes
                attributes.font = UIFont.preferredFont(forTextStyle: .body)
                return attributes
            }
            let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.showAllSpots() })
            return [.customView(configuration: .init(customView: button, placement: .trailing(displayed: .always)))]

        default:
            return []
        }
    }

    private func showAllSpots() {
        navigationController?.pushViewController(YourSpotsViewController(model: model), animated: true)
    }

    /// A first step: add a spot; add a photo to the nearest spot without one; check the spot you're at, or open the
    /// nearest on the map, whose sheet asks once you're there.
    private func start(_ step: StarterView.Step) {
        switch step {
        case .addSpot:
            spotRows.startNewSpot()

        case .addPhoto:
            if let spot = content.nearYouSpots.first {
                openSpotEdit?(spot.id)
            }

        case .check:
            if let path = dataSource?.indexPath(for: .check) {
                collectionView.scrollToItem(at: path, at: .top, animated: true)
            } else if let spot = content.nearYouSpots.min(by: { ($0.distanceMeters ?? .max) < ($1.distanceMeters ?? .max) }) {
                links.open(.spot(id: spot.id))
            }
        }
    }

    /// The match's photo large, growing out of its card and landing back on it; its answers act only while the card
    /// still holds the asset previewed.
    private func preview(_ id: LibraryMatch.ID, assetID: String) {
        guard showsMatch(id, assetID: assetID), case .libraryMatch(let card) = content.rows[.libraryMatch(id)] else {
            return
        }
        let preview = LibraryMatchPreviewController(card: card, placeholder: matchPhotoView(id, assetID: assetID)?.image)
        preview.onAdd = { [weak self] in
            guard let self, showsMatch(id, assetID: assetID) else {
                self?.dismiss(animated: true)
                return
            }
            openSpotEdit?(card.match.spotID, libraryPhotoIDs: [assetID])
        }
        preview.onSkip = { [weak self] in
            self?.dismiss(animated: true) {
                Task { await self?.photos.skip(id, assetID: assetID) }
            }
        }
        preview.preferredTransition = .zoom { [weak self] _ in self?.matchPhotoView(id, assetID: assetID) }
        present(preview, animated: true)
    }

    private func showsMatch(_ id: LibraryMatch.ID, assetID: String) -> Bool {
        guard case .libraryMatch(let card) = content.rows[.libraryMatch(id)] else {
            return false
        }
        return card.match.assetID == assetID
    }

    private func matchPhotoView(_ id: LibraryMatch.ID, assetID: String) -> UIImageView? {
        guard let indexPath = dataSource?.indexPath(for: .libraryMatch(id)),
              let cell = collectionView.cellForItem(at: indexPath) as? LibraryMatchCell,
              cell.shownAssetID == assetID else {
            return nil
        }
        return cell.photoSourceView
    }

    /// What waited for the tab to be seen: a level change and a celebration.
    private func showWhatWaited() {
        showLevel(model.statsSummary)
        celebrateIfNeeded()
    }

    /// The level as a trailing bar item once there's a summary. A change made while the tab is away or covered waits
    /// for it to be seen, so a level-up is seen filling the ring.
    private func showLevel(_ summary: StatsSummary?) {
        let isOnScreen = viewIfLoaded?.window != nil
        guard let summary else {
            levelItem = nil
            navigationItem.setRightBarButton(nil, animated: isOnScreen)
            return
        }
        guard let levelItem else {
            let item = LevelBarItemView(level: summary.level)
            item.addAction(UIAction { [weak self] _ in self?.showLevelCard() }, for: .primaryActionTriggered)
            levelItem = item
            navigationItem.setRightBarButton(UIBarButtonItem(customView: item), animated: isOnScreen)
            return
        }
        if isUnobstructed {
            levelItem.show(summary.level, animated: true)
        }
    }

    private func showLevelCard() {
        guard let summary = model.statsSummary, let item = navigationItem.rightBarButtonItem else {
            return
        }
        present(LevelCardController(summary: summary, weeks: model.weekDots, from: item), animated: true)
    }

    private func applyToCurate() {
        guard case .curatorInvite(.invite(let city)) = content.rows[.curatorInvite] else {
            return
        }
        let editor = SheetTextEditorView(
            text: "",
            placeholder: ContributeKitStrings.Contribute.CuratorApply.placeholder,
            limit: 500,
        )
        let sheet = OptionSheetViewController(
            title: ContributeKitStrings.Contribute.CuratorApply.title(city.cityName),
            message: ContributeKitStrings.Contribute.CuratorApply.message,
            content: editor,
            confirmTitle: ContributeKitStrings.Contribute.CuratorApply.confirm,
            failureTitle: ContributeKitStrings.Contribute.CuratorApply.failed,
        ) { [model, editor] in
            try await model.applyToCurate(city, note: editor.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        present(sheet, animated: true)
    }

    /// One notice for whatever landed together, and the confetti once a foreground session for the moments that earn
    /// it. Shown only once the tab is seen; until then the model keeps it.
    private func celebrateIfNeeded() {
        guard celebrating == nil else {
            return
        }
        celebrating = Task { [weak self] in
            guard let found = await self?.model.nextCelebration() else {
                self?.celebrating = nil
                return
            }
            guard let self else {
                return
            }
            celebrating = nil
            guard canPresent else {
                return
            }
            announce(found.celebration, bursts: found.bursts)
            celebrateIfNeeded()
        }
    }

    private func announce(_ celebration: Celebration, bursts: Bool) {
        model.celebrationDelivered(celebration)
        let counts = model.onTheMap
        let notice = celebration.notice(spotsOnMap: counts.spots, photosOnMap: counts.photos)
        Task { await ToastView().show(
            .icon(predefinedIcon: .success, title: notice.title, subtitle: notice.line),
            for: .seconds(5),
        ) }
        guard bursts else {
            UINotificationFeedbackGenerator(view: view).notificationOccurred(.success)
            return
        }
        let level = levelItem.flatMap { $0.window == nil ? nil : $0 }
        let source: UIView = level ?? navigationController?.navigationBar ?? view
        if ConfettiView.burst(from: source) {
            model.confettiBurst()
        }
    }
}

// MARK: UICollectionViewDelegate

extension ContributeViewController: UICollectionViewDelegate {
    public func collectionView(_: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch dataSource?.itemIdentifier(for: indexPath) {
        case .nearYou, .reviewQueue, .curatorApplications: true
        case .spot(let id): spotRows.shouldSelect(id)
        default: false
        }
    }

    public func scrollViewDidEndDragging(_: UIScrollView, willDecelerate _: Bool) {
        refreshControl.fingerLifted()
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource?.itemIdentifier(for: indexPath) {
        case .nearYou(let id):
            links.open(.spot(id: id))

        case .reviewQueue:
            navigationController?.pushViewController(ReviewQueueViewController(), animated: true)

        case .curatorApplications:
            navigationController?.pushViewController(CuratorApplicationsViewController(), animated: true)

        case .spot(let id):
            spotRows.select(id)

        default:
            break
        }
    }
}

// MARK: - DismissalSentinel

/// Rides in a presented controller's view and reports when that view leaves the window: the presentation closed.
private final class DismissalSentinel: UIView {

    // MARK: Properties

    private var onLeave: (() -> Void)?

    // MARK: Lifecycle

    init(onLeave: @escaping () -> Void) {
        self.onLeave = onLeave
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func didMoveToWindow() {
        super.didMoveToWindow()

        guard window == nil, let onLeave else {
            return
        }
        self.onLeave = nil
        // WORKAROUND: A turn later: the presenter clears `presentedViewController` once the dismissal finishes.
        Task { @MainActor in onLeave() }
    }
}
