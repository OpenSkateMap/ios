// MARK: - SignInMethod

/// One way into the account, as `/v1/me` lists them.
public struct SignInMethod: Codable, Equatable, Hashable, Sendable {
    public enum Provider: String, CaseIterable, Codable, Sendable {
        case apple
        case google
        case email
    }

    public var provider: Provider
    /// The address it signs in with; Apple may hide it behind a relay, or leave it out.
    public var email: String?

    public init(provider: Provider, email: String?) {
        self.provider = provider
        self.email = email
    }
}
