import ComponentKit
import PinLayout
import UIKit

// MARK: - PermissionsViewController

final class PermissionsViewController: UIViewController, UICollectionViewDelegate {

    // MARK: Types

    nonisolated private enum Section: Hashable {
        case location
        case photos
        case notifications
    }

    nonisolated private enum Item: Hashable {
        case location
        case photos
        case fromYourPhotos
        case notifications
    }

    private struct Shown: Equatable {
        var location: PermissionsModel.Access?
        var photos: PermissionsModel.Access?
        var notifications: PermissionsModel.Access?
        var isLibraryEnabled: Bool
        var photosNeedAttention: Bool
    }

    // MARK: Properties

    private let model: PermissionsModel
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout()).softEdges()
    private lazy var dataSource = makeDataSource()
    private var shown: Shown?

    // MARK: Lifecycle

    init(system: SystemAccess) {
        model = PermissionsModel(system: system)
        super.init(nibName: nil, bundle: nil)

        title = ProfileKitStrings.Permissions.title
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        setupViews()
        applySnapshot()
        // The tiles are drawn at the text size and for the appearance (the Photos icon has a dark one), and the state
        // moves under the text at accessibility sizes.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            var snapshot = self.dataSource.snapshot()
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            self.dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        Task { [model] in await model.refresh() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        collectionView.pin
            .all()
    }

    override func updateProperties() {
        super.updateProperties()

        let state = Shown(
            location: model.location,
            photos: model.photos,
            notifications: model.notifications,
            isLibraryEnabled: model.isLibraryEnabled,
            photosNeedAttention: model.photosNeedAttention,
        )
        guard state != shown else {
            return
        }
        shown = state
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Static Functions

    private static func content(title: String, detail: String) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title
        content.textProperties.font = .preferredFont(forTextStyle: .body)
        content.secondaryText = detail
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        return content
    }

    private static func accessories(for item: Item, access: PermissionsModel.Access?) -> [UICellAccessory] {
        switch access {
        case .notAsked:
            [.label(text: ProfileKitStrings.Permissions.allow, options: .init(tintColor: .tintColor))]

        case .allowed, .limited, .denied:
            [destination(of: item, access: access), .label(text: value(of: access) ?? "")]

        case nil:
            []
        }
    }

    /// Limited photos open the system's picker here, a chevron; every other answered row goes to Settings, ↗.
    private static func destination(of item: Item, access: PermissionsModel.Access?) -> UICellAccessory {
        item == .photos && access == .limited ? .disclosureIndicator() : .opensElsewhere()
    }

    /// What the row shows on its trailing side: Allow before iOS has asked, the state after.
    private static func title(of access: PermissionsModel.Access?) -> String? {
        access == .notAsked ? ProfileKitStrings.Permissions.allow : value(of: access)
    }

    private static func detail(of item: Item) -> String {
        switch item {
        case .location: ProfileKitStrings.Permissions.Location.detail
        case .photos: ProfileKitStrings.Permissions.Photos.detail
        case .notifications: ProfileKitStrings.Permissions.Notifications.detail
        case .fromYourPhotos: ProfileKitStrings.Permissions.FromYourPhotos.detail
        }
    }

    /// At accessibility sizes the state goes under the line, where it has the row's width.
    private static func stacked(detail: String, state: String, access: PermissionsModel.Access?) -> NSAttributedString {
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let text = NSMutableAttributedString(
            string: detail + "\n",
            attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel],
        )
        text.append(NSAttributedString(string: state, attributes: [
            .font: UIFont.preferredFont(forTextStyle: .body),
            .foregroundColor: access == .notAsked ? UIColor.tintColor : UIColor.label,
        ]))
        return text
    }

    private static func value(of access: PermissionsModel.Access?) -> String? {
        switch access {
        case .notAsked: ProfileKitStrings.Permissions.State.notAsked
        case .allowed: ProfileKitStrings.Permissions.State.allowed
        case .limited: ProfileKitStrings.Permissions.State.limited
        case .denied: ProfileKitStrings.Permissions.State.denied
        case nil: nil
        }
    }

    // MARK: Functions

    func collectionView(_: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .location: model.location != nil
        case .photos: model.photos != nil
        case .notifications: model.notifications != nil
        case .fromYourPhotos, nil: false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .location:
            act(on: model.location, settings: UIApplication.openSettingsURLString) { await $0.askForLocation() }

        case .photos where model.photos == .limited:
            Task { [model] in await model.editSharedPhotos(from: self) }

        case .photos:
            act(on: model.photos, settings: UIApplication.openSettingsURLString) { await $0.askForPhotos() }

        case .notifications:
            act(on: model.notifications, settings: UIApplication.openNotificationSettingsURLString) {
                await $0.askForNotifications()
            }

        case .fromYourPhotos, nil:
            break
        }
    }

    private func setupViews() {
        view.backgroundColor = .systemGroupedBackground
        collectionView.delegate = self
        view.addSubview(collectionView)
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.location, .photos, .notifications])
        snapshot.appendItems([.location], toSection: .location)
        snapshot.appendItems([.photos, .fromYourPhotos], toSection: .photos)
        snapshot.appendItems([.notifications], toSection: .notifications)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// iOS asks only once; after that, the choice is changed in Settings.
    private func act(on access: PermissionsModel.Access?,
                     settings: String,
                     ask: @escaping (PermissionsModel) async -> Void) {
        if access == .notAsked {
            Task { [model] in await ask(model) }
        } else if let url = URL(string: settings) {
            UIApplication.shared.open(url)
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout.readableList(using: UICollectionLayoutListConfiguration(appearance: .insetGrouped))
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let row = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, for: item)
        }
        let libraryRow = UICollectionView.CellRegistration<SwitchCell, Item> { [weak self] cell, _, _ in
            guard let self else {
                return
            }
            var content = Self.content(
                title: ProfileKitStrings.Permissions.FromYourPhotos.title,
                detail: Self.detail(of: .fromYourPhotos),
            )
            content.image = .symbolTile(
                systemName: "photo.stack.fill",
                color: .systemOrange,
                traitCollection: cell.traitCollection,
            )
            cell.show(content, isOn: model.isLibraryEnabled)
            cell.onChange = { [weak self, model] isOn in
                Task {
                    await model.setLibraryEnabled(isOn)
                    // Turning it on waits for the last clearing; if that still fails, the switch goes back.
                    if model.isLibraryEnabled != isOn {
                        self?.reconfigure(.fromYourPhotos)
                    }
                }
            }
        }
        return UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { view, indexPath, item in
            item == .fromYourPhotos
                ? view.dequeueConfiguredReusableCell(using: libraryRow, for: indexPath, item: item)
                : view.dequeueConfiguredReusableCell(using: row, for: indexPath, item: item)
        }
    }

    private func configure(_ cell: UICollectionViewListCell, for item: Item) {
        let access: PermissionsModel.Access?
        var content: UIListContentConfiguration
        switch item {
        case .location:
            access = model.location
            content = Self.content(
                title: ProfileKitStrings.Permissions.Location.title,
                detail: Self.detail(of: item),
            )
            content.image = .symbolTile(systemName: "location.fill", color: .systemBlue, traitCollection: cell.traitCollection)

        case .photos:
            access = model.photos
            content = Self.content(
                title: ProfileKitStrings.Permissions.Photos.title,
                detail: Self.detail(of: item),
            )
            // The screen's traits: a cell still has the old appearance when the change redraws it.
            content.image = .tile(icon: ProfileKitAsset.photosAppIcon.image, traitCollection: traitCollection)

        case .notifications:
            access = model.notifications
            content = Self.content(
                title: ProfileKitStrings.Notifications.title,
                detail: Self.detail(of: item),
            )
            content.image = .symbolTile(systemName: "bell.badge.fill", color: .systemRed, traitCollection: cell.traitCollection)

        case .fromYourPhotos:
            return
        }
        let accessories: [UICellAccessory]
        if cell.traitCollection.preferredContentSizeCategory.isAccessibilityCategory, let state = Self.title(of: access) {
            content.secondaryText = nil
            content.secondaryAttributedText = Self.stacked(detail: Self.detail(of: item), state: state, access: access)
            accessories = access == .notAsked ? [] : [Self.destination(of: item, access: access)]
        } else {
            accessories = Self.accessories(for: item, access: access)
        }
        cell.applySettingsRow(
            content,
            accessories: accessories,
            value: Self.value(of: access),
            attention: item == .photos && model.photosNeedAttention ? ProfileKitStrings.Profile.Attention.photos : nil,
            hint: Self.detail(of: item),
        )
    }

    private func reconfigure(_ item: Item) {
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems([item])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

}
