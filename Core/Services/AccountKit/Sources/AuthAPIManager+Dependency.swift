import APIClientKit
public import FactoryKit

extension Container {
    public var authAPIManager: Factory<AuthAPIManager> {
        // INVARIANT: Resolved in the body: a capture list would resolve during `autoRegister()`, before the app's bindings.
        self {
            let serverURL = self.apiServerURL()
            return .live { Client.production(serverURL: serverURL, middlewares: $0) }
        }
        .singleton
        .onPreview { .preview }
    }
}
