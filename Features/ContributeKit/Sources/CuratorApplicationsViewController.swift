import ComponentKit
import PinLayout
import ReviewKit
import UIKit

/// Admins' list of curator applications, behind Ways to Help.
final class CuratorApplicationsViewController: UIViewController {

    // MARK: Properties

    let model = CuratorApplicationsModel()

    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout()).softEdges()
    private var dataSource: UICollectionViewDiffableDataSource<Int, CuratorApplication.ID>?
    private var applications = [CuratorApplication.ID: CuratorApplication]()
    private var loading: Task<Void, Never>?

    // MARK: Lifecycle

    init() {
        super.init(nibName: nil, bundle: nil)

        title = ContributeKitStrings.Contribute.CuratorApplications.title
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        loading?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemGroupedBackground
        collectionView.backgroundColor = .systemGroupedBackground
        view.addSubview(collectionView)
        let cell = UICollectionView.CellRegistration<CuratorApplicationCell, CuratorApplication.ID> { [weak self] cell, _, id in
            guard let self, let application = applications[id] else {
                return
            }
            cell.configure(with: application, isDeciding: model.deciding.contains(id))
            cell.onDecide = { [weak self] approve in self?.decide(id, approve: approve) }
        }
        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, indexPath, id in
            view.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        collectionView.pin
            .all()
    }

    override func updateProperties() {
        super.updateProperties()

        _ = model.deciding
        var list = [CuratorApplication]()
        switch model.phase {
        case .loading:
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()

        case .failed(let notice):
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loadFailure(
                ContributeKitStrings.Contribute.CuratorApplications.loadFailed,
                notice: notice,
            ) { [weak self] in self?.load() }

        case .loaded(let loaded):
            list = loaded
            if loaded.isEmpty {
                var empty = UIContentUnavailableConfiguration.empty()
                empty.image = UIImage(systemName: "person.badge.shield.checkmark")
                empty.text = ContributeKitStrings.Contribute.CuratorApplications.empty
                contentUnavailableConfiguration = empty
            } else {
                contentUnavailableConfiguration = nil
            }
        }
        applications = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<Int, CuratorApplication.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(list.map(\.id))
        snapshot.reconfigureItems(list.map(\.id))
        dataSource?.apply(snapshot, animatingDifferences: dataSource?.snapshot().numberOfItems != 0)
    }

    // MARK: Functions

    private func load() {
        guard loading == nil else {
            return
        }
        loading = Task { [weak self, model] in
            await model.load()
            self?.loading = nil
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout.readable { _, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.backgroundColor = .systemGroupedBackground
            return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }
    }

    private func decide(_ id: CuratorApplication.ID, approve: Bool) {
        Task { [model] in
            if await !model.decide(id, approve: approve) {
                ToastView.showFailure(ContributeKitStrings.Contribute.CuratorApplications.failed)
            }
        }
    }
}
