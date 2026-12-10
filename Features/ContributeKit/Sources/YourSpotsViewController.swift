import ComponentKit
import PinLayout
import UIKit

// MARK: - YourSpotsViewController

/// Your Spots in full, behind the tab's See All: one group at a time, picked in the navigation bar's palette.
final class YourSpotsViewController: UIViewController {

    // MARK: Types

    /// Nothing at all yet is its own row, not a group.
    private nonisolated enum Row: Hashable {
        case spot(YourSpot.ID)
        case none
    }

    /// Where the group control is: the bar's palette, or pinned above the list when the bar won't take one.
    private enum PalettePlacement {
        case hidden
        case bar
        case pinned
    }

    // MARK: Properties

    private let model: ContributeModel
    private lazy var rows = YourSpotRows(
        model: model,
        host: self,
        showsBadge: { YourSpotGroup.showsBadge($0.badge) },
        spot: { [weak self] id in self?.spotsByID[id] },
    )
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout()).softEdges()
    private lazy var refreshControl = PullToRefreshControl { [weak self] in
        await self?.model.refresh() == false ? YourSpotRows.showRefreshFailure : nil
    }

    private lazy var palette = GroupPaletteView(actions: YourSpotGroup.allCases.map { group in
        UIAction(title: group.title) { [weak self] _ in
            self?.pickedGroup = group
            self?.setNeedsUpdateProperties()
        }
    })

    private var dataSource: UICollectionViewDiffableDataSource<YourSpotGroup?, Row>?
    /// Nil until the person picks: the first group with spots shows.
    private var pickedGroup: YourSpotGroup?
    private var spotsByID = [YourSpot.ID: YourSpot]()
    private var typicalWait: String?
    private var palettePlacement = PalettePlacement.hidden
    /// The group on screen while it has nothing in it.
    private var emptyGroup: YourSpotGroup? {
        didSet {
            if emptyGroup != oldValue {
                setNeedsUpdateContentUnavailableConfiguration()
            }
        }
    }

    // MARK: Lifecycle

    init(model: ContributeModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)

        title = ContributeKitStrings.Contribute.YourSpots.header
        // WORKAROUND: `.inline` turns into `.always` once there's a back button, so Your Spots grew a large title on a pull.
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground
        collectionView.backgroundColor = .systemBackground
        collectionView.delegate = self
        collectionView.alwaysBounceVertical = true
        collectionView.refreshControl = refreshControl
        view.addSubview(collectionView)
        dataSource = makeDataSource()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        guard palettePlacement == .pinned else {
            collectionView.pin
                .all()
            return
        }
        palette.pin
            .top(view.safeAreaInsets.top)
            .horizontally()
            .height(GroupPaletteView.height)
        collectionView.pin
            .below(of: palette)
            .bottom()
            .horizontally()
    }

    override func updateProperties() {
        super.updateProperties()

        apply(model.spots, typicalWait: YourSpotGroup.typicalWait(hours: model.typicalReviewHours))
    }

    // MARK: Overrides

    override func updateContentUnavailableConfiguration(using _: UIContentUnavailableConfigurationState) {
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

    // MARK: Functions

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout.readable { [weak self] sectionIndex, environment in
            let group = self?.dataSource?.sectionIdentifier(for: sectionIndex) ?? nil
            var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
            configuration.headerMode = .none
            configuration.footerMode = group == .inReview && self?.typicalWait != nil ? .supplementary : .none
            configuration.showsSeparators = false
            configuration.backgroundColor = .systemBackground
            configuration.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
                guard case .spot(let id) = self?.dataSource?.itemIdentifier(for: indexPath) else {
                    return nil
                }
                return self?.rows.swipeActions(for: id)
            }
            let section = NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
            section.contentInsets.top = 0
            section.contentInsets.bottom = 0
            return section
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<YourSpotGroup?, Row> {
        let spotCell = rows.registration
        let emptyCell = UICollectionView.CellRegistration<UICollectionViewListCell, Row> { cell, _, _ in
            var content = UIListContentConfiguration.cell()
            content.text = ContributeKitStrings.Contribute.YourSpots.empty
            content.textProperties.color = .secondaryLabel
            content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
            cell.contentConfiguration = content
            cell.backgroundConfiguration = .clear()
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
        let dataSource = UICollectionViewDiffableDataSource<
            YourSpotGroup?,
            Row,
        >(collectionView: collectionView) { view, indexPath, row in
            switch row {
            case .spot(let id): view.dequeueConfiguredReusableCell(using: spotCell, for: indexPath, item: id)
            case .none: view.dequeueConfiguredReusableCell(using: emptyCell, for: indexPath, item: row)
            }
        }
        dataSource.supplementaryViewProvider = { view, _, indexPath in
            view.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
        }
        return dataSource
    }

    private func apply(_ spots: [YourSpot], typicalWait: String?) {
        let previous = spotsByID
        let waitChanged = typicalWait != self.typicalWait
        self.typicalWait = typicalWait
        spotsByID = Dictionary(spots.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<YourSpotGroup?, Row>()
        let group: YourSpotGroup?
        if spots.isEmpty {
            group = nil
            emptyGroup = nil
            snapshot.appendSections([nil])
            snapshot.appendItems([.none])
        } else {
            let shown = YourSpotGroup.shown(picked: pickedGroup, in: spots)
            group = shown.group
            emptyGroup = shown.spots.isEmpty ? shown.group : nil
            snapshot.appendSections([shown.group])
            snapshot.appendItems(shown.spots.map { .spot($0.id) })
            palette.control.selectedSegmentIndex = YourSpotGroup.allCases.firstIndex(of: shown.group) ?? UISegmentedControl
                .noSegment
        }
        let current = dataSource?.snapshot()
        let isFirstApply = current?.numberOfSections ?? 0 == 0
        let groupChanged = !isFirstApply && current?.sectionIdentifiers != [group]
        snapshot.reconfigureItems(spots.filter { spot in previous[spot.id].map { $0 != spot } ?? false }.map { .spot($0.id) }
            .filter(Set(snapshot.itemIdentifiers).contains))
        if waitChanged, group == .inReview, !groupChanged, !isFirstApply {
            snapshot.reloadSections([group])
        }
        dataSource?.apply(snapshot, animatingDifferences: !isFirstApply && !groupChanged)
        showPalette(!spots.isEmpty)
        if groupChanged {
            collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
        }
    }

    /// In the bar's palette; when the bar won't take one, pinned above the list, so every group stays reachable.
    private func showPalette(_ shows: Bool) {
        switch (shows, palettePlacement) {
        case (true, .hidden):
            if navigationItem.setBottomPalette(palette, height: GroupPaletteView.height) {
                palettePlacement = .bar
            } else {
                palettePlacement = .pinned
                palette.backgroundColor = .systemBackground
                view.addSubview(palette)
                view.setNeedsLayout()
            }

        case (false, .bar):
            navigationItem.setBottomPalette(nil, height: GroupPaletteView.height)
            palettePlacement = .hidden

        case (false, .pinned):
            palette.removeFromSuperview()
            palettePlacement = .hidden
            view.setNeedsLayout()

        case (true, .bar), (true, .pinned), (false, .hidden):
            break
        }
    }
}

// MARK: UICollectionViewDelegate

extension YourSpotsViewController: UICollectionViewDelegate {
    func collectionView(_: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        guard case .spot(let id) = dataSource?.itemIdentifier(for: indexPath) else {
            return false
        }
        return rows.shouldSelect(id)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        if case .spot(let id) = dataSource?.itemIdentifier(for: indexPath) {
            rows.select(id)
        }
    }

    func scrollViewDidEndDragging(_: UIScrollView, willDecelerate _: Bool) {
        refreshControl.fingerLifted()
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
            .horizontally(safeAreaInsets)
            .height(Self.controlHeight)
            .marginHorizontal(16)
    }
}
