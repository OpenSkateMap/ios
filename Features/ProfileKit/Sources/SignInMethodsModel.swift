import AccountKit
import FactoryKit
import Observation

@MainActor
@Observable
final class SignInMethodsModel {

    // MARK: Types

    /// A row whose change is on its way to the server.
    enum Pending: Hashable {
        case method(SignInMethod.Provider)
        case agent(AgentConnection.ID)
    }

    // MARK: Computed Properties

    var account: Account? {
        guard case .signedIn(let account) = authSession.phase else {
            return nil
        }
        return account
    }

    /// Nil until the server has listed them.
    var methods: [SignInMethod]? {
        account?.signInMethods
    }

    var connections: [AgentConnection]? {
        agents.connections
    }

    /// The account keeps at least one way to sign in.
    var isLastMethod: Bool {
        (methods?.count ?? 0) <= 1
    }

    // MARK: Properties

    private(set) var pending = Set<Pending>()
    private(set) var connectionsFailed = false

    @ObservationIgnored @Injected(\.authSession) private var authSession
    @ObservationIgnored @Injected(\.agentConnectionsSession) private var agents

    // MARK: Functions

    func method(_ provider: SignInMethod.Provider) -> SignInMethod? {
        methods?.first { $0.provider == provider }
    }

    func refresh() async {
        async let account: Void = authSession.refreshAccount()
        do {
            try await agents.load()
            connectionsFailed = false
        } catch {
            connectionsFailed = agents.connections == nil
        }
        await account
    }

    func connect(_ provider: SignInMethod.Provider) async throws {
        try await run(.method(provider)) {
            switch provider {
            case .apple: try await self.authSession.connectApple()
            case .google: try await self.authSession.connectGoogle()
            case .email: break
            }
        }
    }

    func sendEmailCode(to email: String) async throws {
        try await authSession.sendConnectEmailCode(to: email)
    }

    func connectEmail(_ email: String, code: String) async throws {
        try await authSession.connectEmail(email, code: code)
    }

    func disconnect(_ provider: SignInMethod.Provider) async throws {
        try await run(.method(provider)) { try await self.authSession.disconnect(provider) }
    }

    func disconnectAgent(_ id: AgentConnection.ID) async throws {
        try await run(.agent(id)) { try await self.agents.disconnect(id) }
    }

    private func run(_ row: Pending, _ change: () async throws -> Void) async throws {
        guard !pending.contains(row) else {
            return
        }
        pending.insert(row)
        defer { pending.remove(row) }
        try await change()
    }
}
