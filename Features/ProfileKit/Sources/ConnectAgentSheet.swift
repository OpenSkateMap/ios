import AccountKit
import ComponentKit
import FactoryKit
import ImageKit
import PinLayout
import UIKit

// MARK: - ConnectAgentSheet

/// An agent asking, through a connect link, to add and edit spots for the account: Allow or Don't Allow.
@MainActor
final class ConnectAgentSheet {

    // MARK: Types

    enum State: Equatable {
        case loading
        case asking(ConnectRequest)
        case allowed(ConnectRequest)
        case denied(ConnectRequest)
        case expired
        case failed
    }

    // MARK: Properties

    private(set) var state = State.loading {
        didSet { render() }
    }

    let sheet: OptionSheetViewController

    private let code: String
    private let content = ConnectAgentView()
    private let session: AgentConnectionsSession
    private var task: Task<Void, Never>?

    // MARK: Lifecycle

    init(code: String) {
        self.code = code
        session = Container.shared.agentConnectionsSession()
        weak var owner: ConnectAgentSheet?
        sheet = OptionSheetViewController(
            title: ProfileKitStrings.ConnectAgent.title,
            message: nil,
            content: content,
            confirmTitle: ProfileKitStrings.ConnectAgent.allow,
            failureTitle: ProfileKitStrings.ConnectAgent.failed,
        ) {
            try await owner?.confirm()
        }
        owner = self
        sheet.closesOnConfirm = false
        sheet.waitsOnStep = true
        sheet.failureMessage = { $0.signInMethodsMessage }
        sheet.secondaryAction = UIAction(title: ProfileKitStrings.ConnectAgent.deny) { [weak self] _ in self?.deny() }
        // INVARIANT: The sheet keeps its controller for as long as it's on screen.
        sheet.onClose = { [self] in task?.cancel() }
        render()
        load()
    }

    // MARK: Functions

    private func load() {
        state = .loading
        task = Task { [weak self, session, code] in
            do {
                let request = try await session.request(code: code)
                self?.state = .asking(request)
            } catch AgentConnectionsError.notFound {
                self?.state = .expired
            } catch is CancellationError {
            } catch {
                self?.state = .failed
            }
        }
    }

    private func confirm() async throws {
        switch state {
        case .asking(let request):
            do {
                try await session.approve(code: code)
                UINotificationFeedbackGenerator(view: content).notificationOccurred(.success)
                state = .allowed(request)
            } catch AgentConnectionsError.notFound {
                state = .expired
            }

        case .failed:
            load()

        case .allowed, .denied, .expired:
            sheet.dismiss(animated: true)

        case .loading:
            break
        }
    }

    private func deny() {
        guard case .asking(let request) = state else {
            return
        }
        sheet.isSecondaryEnabled = false
        sheet.isConfirmEnabled = false
        task = Task { [weak self, session, code] in
            do {
                try await session.deny(code: code)
                self?.state = .denied(request)
            } catch AgentConnectionsError.notFound {
                self?.state = .expired
            } catch is CancellationError {
            } catch {
                ToastView.showFailure(ProfileKitStrings.ConnectAgent.failed, subtitle: error.signInMethodsMessage)
                self?.render()
            }
        }
    }

    private func render() {
        let asks: Bool
        switch state {
        case .loading:
            sheet.setTitle(ProfileKitStrings.ConnectAgent.title)
            sheet.setMessage(nil)
            content.show(nil)
            asks = true

        case .asking(let request):
            sheet.setTitle(ProfileKitStrings.ConnectAgent.asking(request.clientName))
            sheet.setMessage(ProfileKitStrings.ConnectAgent.askingMessage)
            content.show(request)
            asks = true

        case .allowed(let request):
            sheet.setTitle(ProfileKitStrings.ConnectAgent.allowed(request.clientName))
            sheet.setMessage(ProfileKitStrings.ConnectAgent.allowedMessage)
            content.show(request)
            asks = false

        case .denied(let request):
            sheet.setTitle(ProfileKitStrings.ConnectAgent.denied)
            sheet.setMessage(ProfileKitStrings.ConnectAgent.deniedMessage(request.clientName))
            content.show(request)
            asks = false

        case .expired:
            sheet.setTitle(ProfileKitStrings.ConnectAgent.expired)
            sheet.setMessage(ProfileKitStrings.ConnectAgent.expiredMessage)
            content.hide()
            asks = false

        case .failed:
            sheet.setTitle(ProfileKitStrings.ConnectAgent.loadFailed)
            sheet.setMessage(ProfileKitStrings.SignInMethods.Error.offline)
            content.hide()
            asks = false
        }
        sheet.secondaryAction = asks
            ? UIAction(title: ProfileKitStrings.ConnectAgent.deny) { [weak self] _ in self?.deny() }
            : nil
        sheet.isSecondaryEnabled = state != .loading
        sheet.isConfirmEnabled = state != .loading
        let confirmTitle =
            switch state {
            case .loading, .asking: ProfileKitStrings.ConnectAgent.allow
            case .failed: ProfileKitStrings.ConnectAgent.tryAgain
            case .allowed, .denied, .expired: ProfileKitStrings.ConnectAgent.done
            }
        sheet.setConfirmTitle(confirmTitle)
        if sheet.isViewLoaded {
            sheet.contentDidChange()
        }
    }
}

// MARK: - ConnectAgentView

/// The agent's logo, name and site; a spinner while it loads.
final class ConnectAgentView: UIView {

    // MARK: Static Properties

    private static let logoSide: CGFloat = 56

    // MARK: Properties

    private let logoView = UIImageView()
    private let nameLabel = Label()
    private let siteLabel = Label()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var shownBrand: AgentBrand?
    private var shownLogo: URL?
    private var loadingLogo: Task<Void, Never>?

    // MARK: Lifecycle

    init() {
        super.init(frame: .zero)

        logoView.contentMode = .scaleAspectFill
        logoView.clipsToBounds = true
        logoView.layer.cornerRadius = Self.logoSide * 0.2237
        logoView.layer.cornerCurve = .continuous
        logoView.backgroundColor = .tertiarySystemFill
        logoView.isAccessibilityElement = false
        nameLabel.font = .preferredFont(forTextStyle: .headline)
        nameLabel.adjustsFontForContentSizeCategory = true
        siteLabel.font = .preferredFont(forTextStyle: .subheadline)
        siteLabel.adjustsFontForContentSizeCategory = true
        siteLabel.textColor = .secondaryLabel
        for view in [logoView, nameLabel, siteLabel, spinner] {
            addSubview(view)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (view: Self, _) in
            if view.shownLogo == nil, !view.logoView.isHidden {
                view.drawLogo()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        loadingLogo?.cancel()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        spinner.pin
            .center()
            .sizeToFit()
        logoView.pin
            .vCenter()
            .start()
            .size(Self.logoSide)
        let textWidth = bounds.width - Self.logoSide - 12
        let fitting = CGSize(width: textWidth, height: .greatestFiniteMagnitude)
        let nameHeight = nameLabel.sizeThatFits(fitting).height
        let siteHeight = siteLabel.isHidden ? 0 : siteLabel.sizeThatFits(fitting).height
        let gap: CGFloat = siteLabel.isHidden ? 0 : 2
        nameLabel.pin
            .top((bounds.height - nameHeight - gap - siteHeight) / 2)
            .after(of: logoView)
            .width(textWidth)
            .height(nameHeight)
            .marginStart(12)
        siteLabel.pin
            .below(of: nameLabel)
            .after(of: logoView)
            .width(textWidth)
            .height(siteHeight)
            .marginTop(gap)
            .marginStart(12)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: isHidden ? 0 : Self.logoSide)
    }

    // MARK: Functions

    func show(_ request: ConnectRequest?) {
        isHidden = false
        let isLoading = request == nil
        isLoading ? spinner.startAnimating() : spinner.stopAnimating()
        logoView.isHidden = isLoading
        nameLabel.isHidden = isLoading
        nameLabel.text = request?.clientName
        siteLabel.text = request?.clientURL?.host()
        siteLabel.isHidden = isLoading || siteLabel.text == nil
        showLogo(request)
        setNeedsLayout()
    }

    func hide() {
        isHidden = true
        spinner.stopAnimating()
    }

    private func showLogo(_ request: ConnectRequest?) {
        let brand = request.flatMap { AgentBrand(clientName: $0.clientName, clientURL: $0.clientURL) }
        let url = brand == nil ? request?.logoURL : nil
        guard brand != shownBrand || url != shownLogo || logoView.image == nil else {
            return
        }
        shownBrand = brand
        shownLogo = url
        loadingLogo?.cancel()
        drawLogo()
        guard let url else {
            return
        }
        let side = Self.logoSide
        loadingLogo = Task { [weak self] in
            guard let image = try? await Container.shared.imageLoader().image(url, CGSize(width: side, height: side)) else {
                return
            }
            self?.logoView.image = image
        }
    }

    private func drawLogo() {
        logoView.image = .agentTile(shownBrand, side: Self.logoSide, traitCollection: traitCollection)
    }
}
