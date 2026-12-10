import APIClientKit
public import FactoryKit

extension Container {
    public var agentConnectionsManager: Factory<AgentConnectionsManager> {
        self {
            let serverURL = self.apiServerURL()
            return .live(credentials: self.sessionCredentials()) { Client.production(serverURL: serverURL, middlewares: $0) }
        }
        .singleton
        .onPreview { .preview }
    }

    @MainActor
    public var agentConnectionsSession: Factory<AgentConnectionsSession> {
        self { AgentConnectionsSession(api: self.agentConnectionsManager()) }
            .scope(.account)
    }
}
