public import Observation

/// The agents connected to the signed-in account, and approving new ones from a connect link.
@MainActor
@Observable
public final class AgentConnectionsSession {

    // MARK: Properties

    /// Nil until the first load this session.
    public private(set) var connections: [AgentConnection]?

    @ObservationIgnored private let api: AgentConnectionsManager

    // MARK: Lifecycle

    public init(api: AgentConnectionsManager) {
        self.api = api
    }

    // MARK: Functions

    public func load() async throws {
        connections = try await api.connections()
    }

    public func disconnect(_ id: AgentConnection.ID) async throws {
        try await api.disconnect(id)
        connections?.removeAll { $0.id == id }
    }

    public func request(code: String) async throws -> ConnectRequest {
        try await api.request(code)
    }

    public func approve(code: String) async throws {
        try await api.approve(code)
        try? await load()
    }

    public func deny(code: String) async throws {
        try await api.deny(code)
    }
}
