import AccountKit
import AppLinkKit
import ComponentKit
import ContributionsKit
import FactoryKit
import PinLayout
import SpotModelKit
public import UIKit

// MARK: - ContributeViewController

public final class ContributeViewController: UIViewController {

    // MARK: Types

    /// The tab, or all of Your Spots behind its See All.
    enum Mode {
        case tab
        case yourSpots
    }

    private nonisolated enum Section: Hashable {
        case check
        case nearYou
        case photoMatches
        case photos
        case hero
        case starter
        case curator
        case ways
        case yourSpots
        /// Your Spots in full: the group picked at the top.
        case group(YourSpotGroup)
    }

    private nonisolated enum Item: Hashable {
        case check
        case nearYou(SpotIndex.ID)
        case libraryMatch(LibraryMatch.ID)
        case photosNote
        case noNearYou
        case hero
        case starter
        case curatorInvite
        case reviewQueue
        case curatorApplications
        case noSpots
        case spot(YourSpot.ID)
    }

    private enum CelebrationState: Equatable {
        case idle
        case evaluating
    }

    /// The tab's rows beyond Near You and Your Spots, compared as one to reconfigure only what changed.
    private struct Extras: Equatable {
        var curatorCard: CuratorInviteView.Content?
        var atSpot: ContributeModel.AtSpot?
        var starterSteps: Set<StarterView.Step>?
        var showsCuratorApplications = false
    }

    // MARK: Static Properties

    /// Sections that are a single card or row, without a header; From Your Photos' note sits under its cards.
    private static let headerless: Set<Section> = [.check, .hero, .starter, .curator, .photos]

    /// Even, so a header's trailing accessory centres on its title; `sectionSpacing` makes the gaps.
    private static let sectionHeaderMargins = (top: CGFloat(10), bottom: CGFloat(10))
    private static let sectionSpacing: CGFloat = 14
    private static let latestSpots = 3

    // MARK: Properties

    private let mode: Mode
    private let model = ContributeModel()
    private let photos = FromYourPhotosModel()
    @Injected(\.appLinkOpener) private var links
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout()).softEdges()
    private lazy var refreshControl = PullToRefreshControl { [weak self] in
        await self?.model.refresh() == false ? Self.showRefreshFailure : nil
    }

    /// Your Spots in full: which group shows, in the navigation bar under the title.
    private lazy var groupPalette = GroupPaletteView(actions: YourSpotGroup.allCases.map { group in
        UIAction(title: group.title) { [weak self] _ in
            self?.pickedGroup = group
            self?.setNeedsUpdateProperties()
        }
    })

    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>?
    /// Nil until the person picks: the first group with spots shows.
    private var pickedGroup: YourSpotGroup?
    /// The group on screen while it has nothing in it.
    private var emptyGroup: YourSpotGroup? {
        didSet {
            if emptyGroup != oldValue {
                setNeedsUpdateContentUnavailableConfiguration()
            }
        }
    }

    private var spotsByID = [YourSpot.ID: YourSpot]()
    private var nearYou = NearYou()
    private var hasMoreSpots = false
    private var typicalWait: String?
    private var hero = ContributeHeroView.Content(headline: "", message: "")
    private var reviewSubtitle = ""
    private var photosContent = FromYourPhotosModel.Content.hidden
    private var extras = Extras()
    private var isOnScreen = false
    private var celebration = CelebrationState.idle
    /// One burst a foreground session, whatever earns it.
    private var hasBurstConfetti = false
    /// What the last comparison was made from, so an unchanged pass compares nothing.
    private var lastCelebrated: Celebration.Input?
    private var watchingBackground: Task<Void, Never>?
    /// The level in the navigation bar, once there's a summary to show.
    private var levelItem: LevelBarItemView?

    // MARK: Lifecycle

    public convenience init() {
        self.init(mode: .tab)
    }

    override public func viewDidLoad() {
        super.viewDidLoad()

        setupViews()
        dataSource = makeDataSource()
        if mode == .tab {
            model.startStats()
            watchingBackground = Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification) {
                    self?.hasBurstConfetti = false
                }
            }
        }
        // The row tiles are images drawn at the text size.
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

        guard mode == .tab else {
            return
        }
        Task { await model.loadReviewQueue() }
        Task { [model] in
            await model.loadNearYou()
            await model.findSpotHere()
        }
        Task { await photos.refresh() }
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        isOnScreen = true
        showLevel(model.statsSummary)
        celebrateIfNeeded()

        #if DEBUG
        if mode == .tab, ProcessInfo.processInfo.arguments.contains("-OSMConfetti") {
            let hero = dataSource?.indexPath(for: .hero).flatMap { collectionView.cellForItem(at: $0) as? ContributeHeroCell }
            ConfettiView.burst(from: hero?.hero ?? view)
        }
        #endif
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        isOnScreen = false
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        collectionView.pin
            .all()
    }

    override public func updateProperties() {
        super.updateProperties()

        if mode == .tab {
            navigationItem.subtitle = Self.summaryText(for: model.summary)
            showLevel(model.statsSummary)
            celebrateIfNeeded()
        }
        let extras = mode == .tab
            ? Extras(
                curatorCard: model.curatorCard,
                atSpot: model.atSpot,
                starterSteps: model.starterSteps,
                showsCuratorApplications: model.isAdmin,
            )
            : Extras()
        apply(
            extras: extras,
            model.spots,
            typicalWait: YourSpotGroup.typicalWait(hours: model.typicalReviewHours),
            nearYou: model.nearYou,
            hero: Self.heroContent(for: model.summary),
            showsReviewQueue: model.showsReviewQueue,
            reviewSubtitle: Self.reviewSubtitle(waiting: model.reviewWaiting),
            photos: mode == .tab ? photos.content : .hidden,
        )
    }

    isolated deinit {
        watchingBackground?.cancel()
    }

    init(mode: Mode) {
        self.mode = mode
        super.init(nibName: nil, bundle: nil)

        title =
            switch mode {
            case .tab: ContributeKitStrings.Contribute.title
            case .yourSpots: ContributeKitStrings.Contribute.YourSpots.header
            }
        // `.inline` turns into `.always` once there's a back button, so Your Spots grew a large title on a pull.
        navigationItem.largeTitleDisplayMode = mode == .tab ? .inline : .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func updateContentUnavailableConfiguration(using _: UIContentUnavailableConfigurationState) {
        guard let empty = emptyGroup?.emptyState else {
            contentUnavailableConfiguration = nil
            return
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: empty.symbol)
        configuration.text = empty.title
        configuration.secondaryText = empty.message
        contentUnavailableConfiguration = configuration
    }

    // MARK: Static Functions

    static func heroContent(for summary: ContributeModel.Summary) -> ContributeHeroView.Content {
        guard summary.added > 0 else {
            return ContributeHeroView.Content(
                headline: ContributeKitStrings.Contribute.Hero.Empty.headline,
                message: ContributeKitStrings.Contribute.Hero.Empty.message,
            )
        }
        return ContributeHeroView.Content(
            headline: ContributeKitStrings.Contribute.Hero.Summary.headline,
            message: ContributeKitStrings.Contribute.Hero.Summary.message,
        )
    }

    /// What yours add up to, under the title; nothing before the first spot.
    static func summaryText(for summary: ContributeModel.Summary) -> String? {
        guard summary.added > 0 else {
            return nil
        }
        var parts = [ContributeKitStrings.Contribute.Hero.Summary.added(summary.added)]
        if summary.onTheMap > 0 {
            parts.append(ContributeKitStrings.Contribute.Hero.Summary.onTheMap(summary.onTheMap))
        }
        if summary.waiting > 0 {
            parts.append(ContributeKitStrings.Contribute.Hero.Summary.waiting(summary.waiting))
        }
        return parts.joined(separator: " · ")
    }

    static func reviewSubtitle(waiting: Int?) -> String {
        switch waiting {
        case nil: ContributeKitStrings.Contribute.ReviewQueue.subtitle
        case 0: ContributeKitStrings.Contribute.ReviewQueue.nothingWaiting
        case let count?: ContributeKitStrings.Contribute.ReviewQueue.waiting(count)
        }
    }

    private static func showRefreshFailure() {
        ToastView.showFailure(
            ContributeKitStrings.Contribute.RefreshFailed.title,
            subtitle: ContributeKitStrings.Contribute.RefreshFailed.message,
        )
    }

    /// Cards widen with the text size and take the tallest one's measured height: a sideways row keeps estimates.
    private static func railSection(_ environment: any NSCollectionLayoutEnvironment,
                                    spots: [NearYou.Spot]) -> NSCollectionLayoutSection {
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(
            for: NearYouCell.width,
            compatibleWith: environment.traitCollection,
        )
        let width = min(scaled, environment.container.effectiveContentSize.width - 64)
        let height = NearYouCell.height(fitting: spots, width: width, traits: environment.traitCollection)
        let size = NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(height))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
        section.interGroupSpacing = 10
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)
        let header = NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(56)),
            elementKind: UICollectionView.elementKindSectionHeader,
            alignment: .top,
        )
        section.boundarySupplementaryItems = [header]
        return section
    }

    /// Matches as cards in a row like Near You's, wider for the photo.
    private static func matchesSection(_ environment: any NSCollectionLayoutEnvironment,
                                       content: FromYourPhotosModel.Content) -> NSCollectionLayoutSection {
        guard case .matches(let cards, _) = content else {
            return railSection(environment, spots: [])
        }
        let traits = environment.traitCollection
        let scaled = UIFontMetrics(forTextStyle: .body).scaledValue(for: LibraryMatchCell.width, compatibleWith: traits)
        let width = min(scaled, environment.container.effectiveContentSize.width - 64)
        let height = LibraryMatchCell.height(fitting: cards, width: width, traits: traits)
        let size = NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: .absolute(height))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
        section.interGroupSpacing = 10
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

    private static func changedPhotoItems(from old: FromYourPhotosModel.Content,
                                          to new: FromYourPhotosModel.Content) -> [Item] {
        var changed = [Item]()
        if case .matches(let oldCards, _) = old, case .matches(let newCards, _) = new {
            changed += newCards
                .filter { card in oldCards.first { $0.id == card.id }.map { $0 != card } ?? false }
                .map { .libraryMatch($0.id) }
        }
        return changed
    }

    private static func addToSpot(_ spotID: SpotIndex.ID, assetID: String) {
        Container.shared.spotEditOpener()?(spotID, libraryPhotoIDs: [assetID])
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

    private func retry(_ id: YourSpot.ID) {
        Task { [model] in
            if await !model.retry(id) {
                ToastView.showFailure(ContributeKitStrings.Contribute.YourSpots.retryFailed)
            }
        }
    }

    private func discard(_ id: YourSpot.ID) {
        Task { [model] in
            switch await model.discard(id) {
            case .done:
                break

            case .alreadySending:
                ToastView.showFailure(
                    ContributeKitStrings.Contribute.YourSpots.DiscardFailed.title,
                    subtitle: ContributeKitStrings.Contribute.YourSpots.DiscardFailed.sending,
                )

            case .failed:
                ToastView.showFailure(ContributeKitStrings.Contribute.YourSpots.DiscardFailed.title)
            }
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.interSectionSpacing = Self.sectionSpacing
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] sectionIndex, environment in
            let section = self?.dataSource?.sectionIdentifier(for: sectionIndex) ?? .yourSpots
            if section == .nearYou, let spots = self?.nearYou.spots, !spots.isEmpty {
                return Self.railSection(environment, spots: spots)
            }
            if section == .photoMatches {
                return Self.matchesSection(environment, content: self?.photosContent ?? .hidden)
            }
            var configuration = UICollectionLayoutListConfiguration(appearance: section == .ways ? .insetGrouped : .plain)
            configuration.headerMode = Self.headerless.contains(section) || self?.mode == .yourSpots
                ? .none
                : .supplementary
            configuration.footerMode = section == .group(.inReview) && self?.typicalWait != nil ? .supplementary : .none
            configuration.headerTopPadding = 0
            configuration.showsSeparators = section == .ways
            configuration.backgroundColor = .systemBackground
            configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                self?.discardAction(at: indexPath)
            }
            let layoutSection = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            layoutSection.contentInsets.top = 0
            layoutSection.contentInsets.bottom = 0
            return layoutSection
        }, configuration: configuration)
    }

    private func discardAction(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard case .spot(let id) = dataSource?.itemIdentifier(for: indexPath),
              let spot = spotsByID[id],
              spot.isUnsent,
              spot.badge != .sending else {
            return nil
        }
        let discard = UIContextualAction(
            style: .destructive,
            title: ContributeKitStrings.Contribute.YourSpots.discard,
        ) { [weak self] _, _, done in
            self?.discard(id)
            done(true)
        }
        return UISwipeActionsConfiguration(actions: [discard])
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let heroCell = UICollectionView.CellRegistration<ContributeHeroCell, Item> { [weak self] cell, _, _ in
            guard let self else {
                return
            }
            cell.hero.show(hero)
            cell.hero.onAddSpot = { [weak self] in self?.startNewSpot() }
        }
        let spotCell = UICollectionView.CellRegistration<YourSpotCell, YourSpot.ID> { [weak self] cell, _, id in
            guard let self, let spot = spotsByID[id] else {
                return
            }
            cell.configure(with: spot, showsBadge: mode == .tab || YourSpotGroup.showsBadge(spot.badge))
            cell.onRetry = { [weak self] in self?.retry(id) }
            cell.onWayBack = { [weak self] action in self?.goBack(action) }
        }
        let nearYouCell = UICollectionView.CellRegistration<NearYouCell, SpotIndex.ID> { [weak self] cell, _, id in
            guard let self, let spot = nearYou.spots.first(where: { $0.id == id }) else {
                return
            }
            cell.configure(with: spot)
            cell.onAddPhotos = { Container.shared.spotEditOpener()?(id) }
        }
        let matchCell = UICollectionView.CellRegistration<LibraryMatchCell, LibraryMatch.ID> { [weak self] cell, _, id in
            guard let self, case .matches(let cards, _) = photosContent, let card = cards.first(where: { $0.id == id }) else {
                return
            }
            cell.configure(with: card)
            cell.onPreview = { [weak self] assetID in self?.preview(id, assetID: assetID) }
            cell.onAdd = { assetID in Self.addToSpot(card.match.spotID, assetID: assetID) }
            cell.onSkip = { [weak self] assetID in Task { await self?.photos.skip(id, assetID: assetID) } }
        }
        let noteCell = UICollectionView.CellRegistration<LibraryNoteCell, Item> { cell, _, _ in
            cell.onChange = {
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(settings)
                }
            }
        }
        let wayCell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            guard let self else {
                return
            }
            var content = UIListContentConfiguration.subtitleCell()
            switch item {
            case .reviewQueue:
                content.image = .symbolTile(
                    systemName: "checkmark.seal.fill",
                    color: .systemGreen,
                    traitCollection: cell.traitCollection,
                )
                content.text = model.isCurator
                    ? ContributeKitStrings.Contribute.ReviewQueue.title
                    : ContributeKitStrings.ReviewQueue.ownerTitle
                content.secondaryText = reviewSubtitle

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
            // These headers sit inside their section's insets, already on the margin.
            let isInset = section == .ways || section == .photoMatches
                || (section == .nearYou && self?.nearYou.spots.isEmpty == false)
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
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] footer, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = self?.typicalWait
            content.textProperties.font = .preferredFont(forTextStyle: .footnote)
            content.textProperties.color = .secondaryLabel
            content.axesPreservingSuperviewLayoutMargins = .horizontal
            footer.contentConfiguration = content
        }
        let curatorCell = UICollectionView.CellRegistration<ContributeCardCell, Item> { [weak self] cell, _, _ in
            guard let content = self?.extras.curatorCard else {
                return
            }
            let invite = cell.content { CuratorInviteView() }
            invite.configure(with: content)
            invite.onApply = { [weak self] in self?.applyToCurate() }
        }
        let starterCell = UICollectionView.CellRegistration<ContributeCardCell, Item> { [weak self] cell, _, _ in
            guard let done = self?.extras.starterSteps else {
                return
            }
            let starter = cell.content { StarterView() }
            starter.configure(done: done)
            starter.onStep = { [weak self] step in self?.start(step) }
        }
        let checkCell = UICollectionView.CellRegistration<ContributeCardCell, Item> { [weak self] cell, _, _ in
            guard let here = self?.extras.atSpot else {
                return
            }
            let check = cell.content { SpotCheckView() }
            check.setTitle(ContributeKitStrings.Contribute.Check.title(here.spot.title))
            check.isSending = false
            check.onAnswer = { [weak self, weak check] answer in
                check?.isSending = true
                self?.check(answer, at: here)
            }
        }
        let dataSource = UICollectionViewDiffableDataSource<
            Section,
            Item,
        >(collectionView: collectionView) { view, indexPath, item in
            switch item {
            case .nearYou(let id): view.dequeueConfiguredReusableCell(using: nearYouCell, for: indexPath, item: id)

            case .libraryMatch(let id): view.dequeueConfiguredReusableCell(using: matchCell, for: indexPath, item: id)

            case .photosNote: view.dequeueConfiguredReusableCell(using: noteCell, for: indexPath, item: item)

            case .noNearYou: view.dequeueConfiguredReusableCell(using: emptyCell, for: indexPath, item: item)

            case .hero: view.dequeueConfiguredReusableCell(using: heroCell, for: indexPath, item: item)

            case .reviewQueue, .curatorApplications: view.dequeueConfiguredReusableCell(
                    using: wayCell,
                    for: indexPath,
                    item: item,
                )

            case .check: view.dequeueConfiguredReusableCell(using: checkCell, for: indexPath, item: item)

            case .starter: view.dequeueConfiguredReusableCell(using: starterCell, for: indexPath, item: item)

            case .curatorInvite: view.dequeueConfiguredReusableCell(using: curatorCell, for: indexPath, item: item)

            case .noSpots: view.dequeueConfiguredReusableCell(using: emptyCell, for: indexPath, item: item)

            case .spot(let id): view.dequeueConfiguredReusableCell(using: spotCell, for: indexPath, item: id)
            }
        }
        dataSource.supplementaryViewProvider = { view, kind, indexPath in
            kind == UICollectionView.elementKindSectionFooter
                ? view.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
                : view.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func apply(extras: Extras,
                       _ allSpots: [YourSpot],
                       typicalWait: String?,
                       nearYou: NearYou,
                       hero: ContributeHeroView.Content,
                       showsReviewQueue: Bool,
                       reviewSubtitle: String,
                       photos: FromYourPhotosModel.Content) {
        let spots = mode == .tab ? Array(allSpots.prefix(Self.latestSpots)) : allSpots
        let previous = spotsByID
        let previousNearYou = self.nearYou
        let heroChanged = hero != self.hero
        let reviewChanged = reviewSubtitle != self.reviewSubtitle
        let seeAllChanged = (allSpots.count > spots.count) != hasMoreSpots
        let waitChanged = typicalWait != self.typicalWait
        self.typicalWait = typicalWait
        let previousPhotos = photosContent
        photosContent = photos
        spotsByID = Dictionary(spots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.nearYou = nearYou
        hasMoreSpots = allSpots.count > spots.count
        self.hero = hero
        self.reviewSubtitle = reviewSubtitle
        let previousExtras = self.extras
        self.extras = extras
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        if mode == .tab {
            if extras.atSpot != nil {
                snapshot.appendSections([.check])
                snapshot.appendItems([.check])
            }
            if nearYou.hasOrigin {
                snapshot.appendSections([.nearYou])
                snapshot.appendItems(nearYou.spots.isEmpty ? [.noNearYou] : nearYou.spots.map { .nearYou($0.id) })
            }
            snapshot.appendSections([.hero])
            snapshot.appendItems([.hero])
            if extras.starterSteps != nil {
                snapshot.appendSections([.starter])
                snapshot.appendItems([.starter])
            }
            appendPhotos(photos, to: &snapshot)
            if extras.curatorCard != nil {
                snapshot.appendSections([.curator])
                snapshot.appendItems([.curatorInvite])
            }
            let ways = (showsReviewQueue ? [Item.reviewQueue] : []) + (extras.showsCuratorApplications
                ? [.curatorApplications]
                : [])
            if !ways.isEmpty {
                snapshot.appendSections([.ways])
                snapshot.appendItems(ways)
            }
        }
        let groupChanged: Bool
        if mode == .yourSpots, !spots.isEmpty {
            let (group, spots) = YourSpotGroup.shown(picked: pickedGroup, in: spots)
            snapshot.appendSections([.group(group)])
            snapshot.appendItems(spots.map { .spot($0.id) })
            emptyGroup = spots.isEmpty ? group : nil
            groupPalette.control.selectedSegmentIndex = YourSpotGroup.allCases.firstIndex(of: group) ?? UISegmentedControl
                .noSegment
            groupChanged = dataSource?.snapshot().sectionIdentifiers.contains(.group(group)) == false
        } else {
            emptyGroup = nil
            groupChanged = false
            snapshot.appendSections([.yourSpots])
            snapshot.appendItems(spots.isEmpty ? [.noSpots] : spots.map { .spot($0.id) })
        }
        var changed = spots.filter { spot in previous[spot.id].map { $0 != spot } ?? false }.map { Item.spot($0.id) }
        changed += nearYou.spots
            .filter { spot in previousNearYou.spots.first { $0.id == spot.id }.map { $0 != spot } ?? false }
            .map { Item.nearYou($0.id) }
        if heroChanged {
            changed.append(.hero)
        }
        if reviewChanged, showsReviewQueue {
            changed.append(.reviewQueue)
        }
        if extras.curatorCard != previousExtras.curatorCard {
            changed.append(.curatorInvite)
        }
        if extras.atSpot != previousExtras.atSpot {
            changed.append(.check)
        }
        if extras.starterSteps != previousExtras.starterSteps {
            changed.append(.starter)
        }
        changed += Self.changedPhotoItems(from: previousPhotos, to: photos)
        let shown = Set(snapshot.itemIdentifiers)
        snapshot.reconfigureItems(changed.filter(shown.contains))
        // The empty state lays Near You out as a list, whose header keeps the margins a rail's insets gave it.
        let reloadsHeaders = nearYou.cityName != previousNearYou.cityName
            || nearYou.spots.isEmpty != previousNearYou.spots.isEmpty
            || seeAllChanged
        if reloadsHeaders || waitChanged, let current = dataSource?.snapshot() {
            let kept = Set(current.sectionIdentifiers).intersection(snapshot.sectionIdentifiers)
            snapshot.reloadSections([Section.nearYou, .yourSpots, .group(.inReview)].filter(kept.contains))
        }
        let isFirstApply = dataSource?.snapshot().numberOfItems == 0
        dataSource?.apply(snapshot, animatingDifferences: !isFirstApply && !groupChanged)
        guard mode == .yourSpots else {
            return
        }
        showGroupPalette(!spots.isEmpty)
        if groupChanged, !isFirstApply {
            collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        }
    }

    private func showGroupPalette(_ shows: Bool) {
        guard shows != (groupPalette.superview != nil) else {
            return
        }
        navigationItem.setBottomPalette(shows ? groupPalette : nil, height: GroupPaletteView.height)
    }

    private func headerAccessories(for section: Section?) -> [UICellAccessory] {
        switch section {
        case .nearYou:
            guard let city = nearYou.cityName else {
                return []
            }
            return [.label(
                text: city,
                options: .init(tintColor: .secondaryLabel, font: .preferredFont(forTextStyle: .subheadline)),
            )]

        case .yourSpots where mode == .tab && hasMoreSpots:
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

    private func appendPhotos(_ photos: FromYourPhotosModel.Content,
                              to snapshot: inout NSDiffableDataSourceSnapshot<Section, Item>) {
        switch photos {
        case .hidden:
            break

        case .matches(let cards, let isLimited):
            snapshot.appendSections([.photoMatches])
            snapshot.appendItems(cards.map { .libraryMatch($0.id) })
            if isLimited {
                snapshot.appendSections([.photos])
                snapshot.appendItems([.photosNote])
            }
        }
    }

    private func showAllSpots() {
        navigationController?.pushViewController(ContributeViewController(mode: .yourSpots), animated: true)
    }

    /// A first step: add a spot; add a photo to the nearest spot without one; check the spot you're at, or open the
    /// nearest on the map, whose sheet asks once you're there.
    private func start(_ step: StarterView.Step) {
        switch step {
        case .addSpot:
            startNewSpot()

        case .addPhoto:
            if let spot = nearYou.spots.first {
                Container.shared.spotEditOpener()?(spot.id)
            }

        case .check:
            if let path = dataSource?.indexPath(for: .check) {
                collectionView.scrollToItem(at: path, at: .top, animated: true)
            } else if let spot = nearYou.spots.min(by: { ($0.distanceMeters ?? .max) < ($1.distanceMeters ?? .max) }) {
                links.open(.spot(id: spot.id))
            }
        }
    }

    private func startNewSpot() {
        present(NewSpotSheetController(), animated: true)
    }

    /// The match's photo large, growing out of its card and landing back on it; its answers are the card's, for the
    /// asset previewed even if the card has moved on to another.
    private func preview(_ id: LibraryMatch.ID, assetID: String) {
        guard case .matches(let cards, _) = photosContent,
              let card = cards.first(where: { $0.id == id && $0.match.assetID == assetID }) else {
            return
        }
        let preview = LibraryMatchPreviewController(card: card, placeholder: matchPhotoView(id, assetID: assetID)?.image)
        preview.onAdd = { Self.addToSpot(card.match.spotID, assetID: assetID) }
        preview.onSkip = { [weak self] in
            self?.dismiss(animated: true) {
                Task { await self?.photos.skip(id, assetID: assetID) }
            }
        }
        preview.preferredTransition = .zoom { [weak self] _ in self?.matchPhotoView(id, assetID: assetID) }
        present(preview, animated: true)
    }

    private func matchPhotoView(_ id: LibraryMatch.ID, assetID: String) -> UIImageView? {
        guard let indexPath = dataSource?.indexPath(for: .libraryMatch(id)),
              let cell = collectionView.cellForItem(at: indexPath) as? LibraryMatchCell,
              cell.shownAssetID == assetID else {
            return nil
        }
        return cell.photoSourceView
    }

    /// The level as a trailing bar item once there's a summary. A change made while the tab is away waits for it to
    /// come back, so a level-up is seen filling the ring.
    private func showLevel(_ summary: StatsSummary?) {
        guard mode == .tab else {
            return
        }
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
        if isOnScreen {
            levelItem.show(summary.level, animated: true)
        }
    }

    private func showLevelCard() {
        guard let summary = model.statsSummary, let item = navigationItem.rightBarButtonItem else {
            return
        }
        present(LevelCardController(summary: summary, weeks: model.weekDots, from: item), animated: true)
    }

    private func showTimeline(of spot: YourSpot) {
        let sheet = OptionSheetViewController(
            title: spot.title,
            message: nil,
            content: ReviewTimelineView(isEdit: spot.isEdit, stage: .withReviewers, typicalWait: typicalWait),
            tint: nil,
            confirmTitle: ContributeKitStrings.ReviewTimeline.close,
        ) { }
        present(sheet, animated: true)
    }

    private func applyToCurate() {
        guard case .invite(let city) = extras.curatorCard else {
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
            tint: nil,
            confirmTitle: ContributeKitStrings.Contribute.CuratorApply.confirm,
            failureTitle: ContributeKitStrings.Contribute.CuratorApply.failed,
        ) { [model, editor] in
            try await model.applyToCurate(city, note: editor.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        present(sheet, animated: true)
    }

    private func check(_ answer: SpotCheckAnswer, at here: ContributeModel.AtSpot) {
        Task { [model] in
            do {
                _ = try await model.check(answer, at: here)
                await SpotCheckView.confirm(answer, appliedAtOnce: model.isAdmin, from: view)
            } catch {
                SpotCheckView.showFailure()
                setNeedsUpdateProperties()
                if let path = dataSource?.indexPath(for: .check),
                   let check = (collectionView.cellForItem(at: path) as? ContributeCardCell)?.content as? SpotCheckView {
                    check.isSending = false
                }
            }
        }
    }

    /// Compares the latest stats and history with what was announced, once the tab is on screen: one notice for
    /// whatever landed together, and the confetti once a foreground session for the moments that earn it.
    private func celebrateIfNeeded() {
        guard mode == .tab, isOnScreen, celebration == .idle, let input = model.celebrationInput, input != lastCelebrated else {
            return
        }
        celebration = .evaluating
        lastCelebrated = input
        Task { [weak self, model] in
            let found = await model.celebrate(input)
            guard let self else {
                return
            }
            celebration = .idle
            if let found {
                announce(found)
            }
            if model.celebrationInput != input {
                celebrateIfNeeded()
            }
        }
    }

    private func announce(_ celebration: Celebration) {
        let counts = model.onTheMap
        let notice = celebration.notice(spotsOnMap: counts.spots, photosOnMap: counts.photos)
        Task { await ToastView().show(
            .icon(predefinedIcon: .success, title: notice.title, subtitle: notice.line),
            for: .seconds(5),
        ) }
        guard celebration.moments.first?.isConfetti == true, !hasBurstConfetti else {
            UINotificationFeedbackGenerator(view: view).notificationOccurred(.success)
            return
        }
        hasBurstConfetti = true
        let level = levelItem.flatMap { $0.window == nil ? nil : $0 }
        ConfettiView.burst(from: level ?? navigationController?.navigationBar ?? view)
    }

    private func goBack(_ action: YourSpot.WayBack.Action) {
        switch action {
        case .newSpot: startNewSpot()
        case .suggestEdit(let spotID): Container.shared.spotEditOpener()?(spotID)
        case .addPhotos(let spots): spots.first.map { Container.shared.spotEditOpener()?($0.id) }
        }
    }
}

// MARK: UICollectionViewDelegate

extension ContributeViewController: UICollectionViewDelegate {
    public func collectionView(_: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch dataSource?.itemIdentifier(for: indexPath) {
        case .nearYou, .reviewQueue, .curatorApplications: true
        case .spot(let id): spotsByID[id].map { $0.spotID != nil || $0.badge == .pending } ?? false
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
            guard let spot = spotsByID[id] else {
                break
            }
            if let spotID = spot.spotID {
                links.open(.spot(id: spotID))
            } else if spot.badge == .pending {
                showTimeline(of: spot)
            }

        default:
            break
        }
    }
}

// MARK: - GroupPaletteView

/// Your Spots' group control as the navigation bar's palette: on the page's margins, 8 pt clear of the list, a 40 pt
/// strip with 15 pt titles like a chat list's folder tabs. It lays the control out itself, since in a bar the control
/// asks for its own height.
private final class GroupPaletteView: UIView {

    // MARK: Static Properties

    static let height = controlHeight + bottomInset

    private static let controlHeight: CGFloat = 40
    private static let bottomInset: CGFloat = 8

    // MARK: Properties

    let control: UISegmentedControl

    // MARK: Lifecycle

    init(actions: [UIAction]) {
        control = UISegmentedControl(frame: .zero, actions: actions)
        super.init(frame: .zero)
        control.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 15, weight: .medium)], for: .normal)
        addSubview(control)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        control.pin
            .top()
            .horizontally(16)
            .height(Self.controlHeight)
    }
}
