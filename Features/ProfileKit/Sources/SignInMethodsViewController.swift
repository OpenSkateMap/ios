import AccountKit
import ComponentKit
import PinLayout
import UIKit

// MARK: - SignInMethodsViewController

final class SignInMethodsViewController: UIViewController, UICollectionViewDelegate {

    // MARK: Types

    nonisolated private enum Section: Hashable {
        case methods
        case agents
        case account
    }

    nonisolated private enum Item: Hashable {
        case method(SignInMethod.Provider)
        case agent(AgentConnection.ID)
        case agentsLoading
        case noAgents
        case account
    }

    /// What the screen shows; it's redrawn only when this changes.
    private struct Shown: Equatable {
        var account: Account?
        var connections: [AgentConnection]?
        var pending: Set<SignInMethodsModel.Pending>
        var connectionsFailed: Bool
    }

    // MARK: Properties

    private let model = SignInMethodsModel()
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: makeLayout()).softEdges()
    private lazy var dataSource = makeDataSource()
    private var shown: Shown?
    private var actionTask: Task<Void, Never>?

    // MARK: Lifecycle

    init() {
        super.init(nibName: nil, bundle: nil)

        title = ProfileKitStrings.SignInMethods.title
        navigationItem.largeTitleDisplayMode = .never
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        actionTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.tintColor = .label
        collectionView.delegate = self
        view.addSubview(collectionView)
        Task { [model] in await model.refresh() }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            var snapshot = self.dataSource.snapshot()
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
            self.dataSource.apply(snapshot, animatingDifferences: false)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        collectionView.pin
            .all()
    }

    override func updateProperties() {
        super.updateProperties()

        let state = Shown(
            account: model.account,
            connections: model.connections,
            pending: model.pending,
            connectionsFailed: model.connectionsFailed,
        )
        guard state != shown else {
            return
        }
        shown = state
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        snapshot.appendSections([.methods, .agents, .account])
        snapshot.appendItems(SignInMethod.Provider.allCases.map(Item.method), toSection: .methods)
        let agents: [Item] =
            switch state.connections {
            case nil: state.connectionsFailed ? [.noAgents] : [.agentsLoading]
            case let connections? where connections.isEmpty: [.noAgents]
            case let connections?: connections.map { .agent($0.id) }
            }
        snapshot.appendItems(agents, toSection: .agents)
        snapshot.appendItems([.account], toSection: .account)
        snapshot.reconfigureItems(snapshot.itemIdentifiers)
        snapshot.reloadSections([.methods])
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: Functions

    func collectionView(_: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .method(let provider): model.methods != nil && model.method(provider) == nil
        case .account: model.account != nil
        case .agent, .agentsLoading, .noAgents, nil: false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .method(let provider):
            connect(provider)

        case .account:
            openAccountActions(at: indexPath)

        case .agent, .agentsLoading, .noAgents, nil:
            break
        }
    }

    private func makeLayout() -> UICollectionViewLayout {
        var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        configuration.headerMode = .supplementary
        configuration.footerMode = .supplementary
        return UICollectionViewCompositionalLayout.readable(sectionProvider: { _, environment in
            NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        })
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let cell = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, for: item)
        }
        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            var content = UIListContentConfiguration.header()
            content.text = self?.dataSource.sectionIdentifier(for: indexPath.section) == .agents
                ? ProfileKitStrings.SignInMethods.Agents.title
                : nil
            header.contentConfiguration = content
        }
        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] footer, _, indexPath in
            var content = UIListContentConfiguration.footer()
            content.text = self?.footerText(for: self?.dataSource.sectionIdentifier(for: indexPath.section))
            footer.contentConfiguration = content
        }
        let dataSource = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { view, path, item in
            view.dequeueConfiguredReusableCell(using: cell, for: path, item: item)
        }
        dataSource.supplementaryViewProvider = { view, kind, path in
            kind == UICollectionView.elementKindSectionHeader
                ? view.dequeueConfiguredReusableSupplementary(using: header, for: path)
                : view.dequeueConfiguredReusableSupplementary(using: footer, for: path)
        }
        return dataSource
    }

    private func footerText(for section: Section?) -> String? {
        switch section {
        case .methods: model.methods != nil && model.isLastMethod ? ProfileKitStrings.SignInMethods.lastMethod : nil
        case .agents: ProfileKitStrings.SignInMethods.Agents.footer
        case .account, nil: nil
        }
    }

    private func configure(_ cell: UICollectionViewListCell, for item: Item) {
        var content = UIListContentConfiguration.subtitleCell()
        content.textProperties.font = .preferredFont(forTextStyle: .body)
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        var accessories = [UICellAccessory]()
        var value: String?
        switch item {
        case .method(let provider):
            content.text = provider.title
            content.image = provider.tile(traitCollection: cell.traitCollection)
            if model.pending.contains(.method(provider)) {
                accessories = [.spinner()]
            }
            if let method = model.method(provider) {
                content.secondaryText = method.email
                content.secondaryTextProperties.numberOfLines = 1
                content.secondaryTextProperties.lineBreakMode = .byTruncatingMiddle
                value = method.email.map(ProfileKitStrings.SignInMethods.connectedAs) ?? ProfileKitStrings.SignInMethods.connected
                if accessories.isEmpty {
                    accessories = [
                        .label(text: ProfileKitStrings.SignInMethods.connected, options: .init(tintColor: .secondaryLabel)),
                        menuAccessory(for: provider),
                    ]
                }
            } else if accessories.isEmpty {
                let isKnown = model.methods != nil
                accessories = [.label(
                    text: ProfileKitStrings.SignInMethods.connect,
                    options: .init(tintColor: isKnown ? .tintColor : .tertiaryLabel),
                )]
                value = ProfileKitStrings.SignInMethods.notConnected
            }

        case .agent(let id):
            guard let connection = model.connections?.first(where: { $0.id == id }) else {
                return
            }
            content.text = connection.clientName
            content.secondaryText = ProfileKitStrings.SignInMethods.Agents.connectedOn(
                connection.createdAt.formatted(date: .abbreviated, time: .omitted)
            )
            content.image = .agentTile(AgentBrand(clientName: connection.clientName), traitCollection: cell.traitCollection)
            accessories = model.pending.contains(.agent(id)) ? [.spinner()] : [agentMenuAccessory(for: connection)]

        case .agentsLoading:
            content = .cell()
            content.text = ProfileKitStrings.SignInMethods.Agents.loading
            content.textProperties.color = .secondaryLabel
            accessories = [.spinner()]

        case .noAgents:
            content = .cell()
            content.text = ProfileKitStrings.SignInMethods.Agents.none
            content.textProperties.color = .secondaryLabel

        case .account:
            content.text = ProfileKitStrings.SignInMethods.account
            content.secondaryText = model.account?.email
            content.image = .symbolTile(
                systemName: "person.crop.circle.fill",
                color: .systemGray,
                traitCollection: cell.traitCollection,
            )
        }
        cell.applySettingsRow(content, accessories: accessories, value: value, attention: nil)
    }

    private func menuAccessory(for provider: SignInMethod.Provider) -> UICellAccessory {
        let disconnect = UIAction(
            title: ProfileKitStrings.SignInMethods.disconnect,
            image: UIImage(systemName: "minus.circle"),
            attributes: model.isLastMethod ? [.destructive, .disabled] : .destructive,
        ) { [weak self] _ in
            self?.confirmDisconnect(provider)
        }
        return .moreButton(menu: UIMenu(children: [disconnect]), label: ProfileKitStrings.SignInMethods.A11y.more(provider.title))
    }

    private func agentMenuAccessory(for connection: AgentConnection) -> UICellAccessory {
        let disconnect = UIAction(
            title: ProfileKitStrings.SignInMethods.disconnect,
            image: UIImage(systemName: "minus.circle"),
            attributes: .destructive,
        ) { [weak self] _ in
            self?.confirmDisconnect(connection)
        }
        return .moreButton(
            menu: UIMenu(children: [disconnect]),
            label: ProfileKitStrings.SignInMethods.A11y.more(connection.clientName),
        )
    }

    private func connect(_ provider: SignInMethod.Provider) {
        guard provider != .email else {
            return connectEmail()
        }
        run(failureTitle: ProfileKitStrings.SignInMethods.ConnectFailed.title) { model in
            try await model.connect(provider)
        }
    }

    private func connectEmail() {
        let model = model
        let sheet = EmailCodeSheet.make(
            title: ProfileKitStrings.SignInMethods.Email.title,
            message: ProfileKitStrings.SignInMethods.Email.message,
            confirmTitle: ProfileKitStrings.SignInMethods.connect,
            failureTitle: ProfileKitStrings.SignInMethods.ConnectFailed.title,
            sendCode: { try await model.sendEmailCode(to: $0) },
            verify: { try await model.connectEmail($0, code: $1) },
            failureMessage: { $0.signInMethodsMessage },
        )
        present(sheet, animated: true)
    }

    private func confirmDisconnect(_ provider: SignInMethod.Provider) {
        confirm(
            title: ProfileKitStrings.SignInMethods.ConfirmDisconnect.title(provider.title),
            message: ProfileKitStrings.SignInMethods.ConfirmDisconnect.message(provider.title),
        ) { [weak self] in
            self?.run(failureTitle: ProfileKitStrings.SignInMethods.DisconnectFailed.title) { model in
                try await model.disconnect(provider)
            }
        }
    }

    private func confirmDisconnect(_ connection: AgentConnection) {
        confirm(
            title: ProfileKitStrings.SignInMethods.ConfirmDisconnect.title(connection.clientName),
            message: ProfileKitStrings.SignInMethods.Agents.confirmMessage(connection.clientName),
        ) { [weak self] in
            self?.run(failureTitle: ProfileKitStrings.SignInMethods.DisconnectFailed.title) { model in
                try await model.disconnectAgent(connection.id)
            }
        }
    }

    private func confirm(title: String, message: String, then disconnect: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: ProfileKitStrings.SignInMethods.disconnect, style: .destructive) { _ in
            disconnect()
        })
        alert.addAction(UIAlertAction(title: ProfileKitStrings.Common.cancel, style: .cancel))
        present(alert, animated: true)
    }

    private func run(failureTitle: String, _ action: @escaping (SignInMethodsModel) async throws -> Void) {
        guard actionTask == nil else {
            return
        }
        actionTask = Task { [weak self, model] in
            do {
                try await action(model)
            } catch is CancellationError {
            } catch AuthAPIError.unauthorized {
            } catch {
                ToastView.showFailure(failureTitle, subtitle: error.signInMethodsMessage)
            }
            self?.actionTask = nil
        }
    }

    private func openAccountActions(at indexPath: IndexPath) {
        guard let account = model.account, let row = collectionView.cellForItem(at: indexPath) else {
            return
        }
        let actions: [ActionPopoverController.Action] = [
            .init(title: ProfileKitStrings.Profile.Account.copyEmail) { UIPasteboard.general.string = account.email },
            .init(title: ProfileKitStrings.Profile.Account.copyUserID) { UIPasteboard.general.string = account.id },
        ]
        present(ActionPopoverController(actions: actions, from: row), animated: true)
    }
}

// MARK: - SignInMethod.Provider

extension SignInMethod.Provider {
    var title: String {
        switch self {
        case .apple: ProfileKitStrings.SignInMethods.Provider.apple
        case .google: ProfileKitStrings.SignInMethods.Provider.google
        case .email: ProfileKitStrings.SignInMethods.Provider.email
        }
    }

    func tile(traitCollection: UITraitCollection) -> UIImage {
        switch self {
        case .apple:
            .symbolTile(systemName: "apple.logo", color: .black, traitCollection: traitCollection)
        case .google:
            .tile(glyph: .googleMark, fill: .color(.white), glyphScale: 0.58, tintsGlyph: false, traitCollection: traitCollection)
        case .email:
            .symbolTile(systemName: "envelope.fill", color: .systemBlue, traitCollection: traitCollection)
        }
    }
}

// MARK: - UICellAccessory

extension UICellAccessory {
    /// ⋯ on a row's trailing side, opening its menu.
    fileprivate static func moreButton(menu: UIMenu, label: String) -> UICellAccessory {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "ellipsis.circle")
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 0)
        let button = UIButton(configuration: configuration)
        button.menu = menu
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = label
        button.sizeToFit()
        return .customView(configuration: .init(customView: button, placement: .trailing(at: { $0.count })))
    }
}

// MARK: - Error

extension Error {
    /// The line under a failed connect or disconnect's toast.
    var signInMethodsMessage: String? {
        switch self as any Error {
        case AuthAPIError.alreadyLinkedElsewhere: ProfileKitStrings.SignInMethods.Error.alreadyLinked
        case AuthAPIError.lastMethod: ProfileKitStrings.SignInMethods.lastMethodShort
        case AuthAPIError.offline, AgentConnectionsError.offline: ProfileKitStrings.SignInMethods.Error.offline
        case AuthAPIError.rejected: ProfileKitStrings.SignInMethods.Error.rejected
        case GoogleSignInError.notConfigured, GoogleSignInError.failed, is AppleSignInError:
            ProfileKitStrings.SignInMethods.Error.providerFailed
        default: nil
        }
    }
}
