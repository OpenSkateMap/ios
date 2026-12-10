public import APIClientKit
import Foundation
public import OpenAPIRuntime

// MARK: - AgentConnectionsManager

public struct AgentConnectionsManager: Sendable {
    public var request: @Sendable (_ code: String) async throws -> ConnectRequest
    public var approve: @Sendable (_ code: String) async throws -> Void
    public var deny: @Sendable (_ code: String) async throws -> Void
    public var connections: @Sendable () async throws -> [AgentConnection]
    public var disconnect: @Sendable (_ id: AgentConnection.ID) async throws -> Void

    public init(request: @escaping @Sendable (_ code: String) async throws -> ConnectRequest,
                approve: @escaping @Sendable (_ code: String) async throws -> Void,
                deny: @escaping @Sendable (_ code: String) async throws -> Void,
                connections: @escaping @Sendable () async throws -> [AgentConnection],
                disconnect: @escaping @Sendable (_ id: AgentConnection.ID) async throws -> Void) {
        self.request = request
        self.approve = approve
        self.deny = deny
        self.connections = connections
        self.disconnect = disconnect
    }
}

extension AgentConnectionsManager {
    public static func live(credentials: SessionCredentials,
                            makeClient: @escaping @Sendable ([any ClientMiddleware]) -> Client) -> AgentConnectionsManager {
        @Sendable
        func authorized<Output>(_ call: (Client) async throws -> Output) async throws -> Output {
            try await credentials.authorized(
                makeClient,
                signedOut: AgentConnectionsError.signedOut,
                offline: AgentConnectionsError.offline,
                failure: { $0.status == 404 ? AgentConnectionsError.notFound : AgentConnectionsError.failed },
                call,
            )
        }

        return AgentConnectionsManager(
            request: { code in
                let request = try await authorized { try await $0.getConnectRequest(path: .init(code: code)).ok.body.json.data }
                return ConnectRequest(
                    clientName: request.clientName,
                    clientURL: request.clientUri.flatMap(URL.init(string:)),
                    logoURL: request.logoUri.flatMap(URL.init(string:)),
                    scopes: request.scopes,
                )
            },
            approve: { code in
                _ = try await authorized { try await $0.approveConnectRequest(path: .init(code: code)) }
            },
            deny: { code in
                _ = try await authorized { try await $0.denyConnectRequest(path: .init(code: code)) }
            },
            connections: {
                try await authorized { try await $0.listConnections().ok.body.json.data }.map {
                    AgentConnection(id: $0.id, clientName: $0.clientName, createdAt: $0.createdAt)
                }
            },
            disconnect: { id in
                _ = try await authorized { try await $0.deleteConnection(path: .init(connectionId: id)) }
            },
        )
    }

    public static let preview = AgentConnectionsManager(
        request: { _ in ConnectRequest(clientName: "Claude", scopes: ["spots:write"]) },
        approve: { _ in },
        deny: { _ in },
        connections: {
            [AgentConnection(id: "preview-agent", clientName: "Claude", createdAt: Date(timeIntervalSince1970: 1_791_590_400))]
        },
        disconnect: { _ in },
    )
}
