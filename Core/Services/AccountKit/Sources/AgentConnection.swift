public import Foundation

// MARK: - AgentConnection

/// An agent the account let in through MCP; it can add and edit spots for the account.
public struct AgentConnection: Equatable, Identifiable, Sendable {
    public var id: String
    public var clientName: String
    public var createdAt: Date

    public init(id: String, clientName: String, createdAt: Date) {
        self.id = id
        self.clientName = clientName
        self.createdAt = createdAt
    }
}

// MARK: - ConnectRequest

/// What an agent asks for with a connect code, before the account allows it.
public struct ConnectRequest: Equatable, Sendable {
    public var clientName: String
    public var clientURL: URL?
    public var logoURL: URL?
    public var scopes: [String]

    public init(clientName: String, clientURL: URL? = nil, logoURL: URL? = nil, scopes: [String] = []) {
        self.clientName = clientName
        self.clientURL = clientURL
        self.logoURL = logoURL
        self.scopes = scopes
    }
}

// MARK: - AgentConnectionsError

public enum AgentConnectionsError: Error, Equatable {
    /// The connect code is unknown or has expired.
    case notFound
    case signedOut
    case offline
    case failed
}
