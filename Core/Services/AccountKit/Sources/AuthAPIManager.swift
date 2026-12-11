public import APIClientKit
import Foundation
public import OpenAPIRuntime

// MARK: - AuthAPIManager

public struct AuthAPIManager: Sendable {
    public var signInWithApple: @Sendable (_ credential: AppleCredential) async throws -> SignedInAccount
    public var signInWithGoogle: @Sendable (_ credential: GoogleCredential) async throws -> SignedInAccount
    public var sendEmailCode: @Sendable (_ email: String) async throws -> Void
    public var signInWithEmail: @Sendable (_ email: String, _ code: String) async throws -> SignedInAccount
    public var me: @Sendable (_ token: String) async throws -> Account
    public var signOut: @Sendable (_ token: String) async throws -> Void
    public var deleteAccount: @Sendable (_ token: String) async throws -> Void
    public var linkApple: @Sendable (_ token: String, _ credential: AppleCredential) async throws -> [SignInMethod]
    public var linkGoogle: @Sendable (_ token: String, _ credential: GoogleCredential) async throws -> [SignInMethod]
    public var sendLinkEmailCode: @Sendable (_ token: String, _ email: String) async throws -> Void
    public var linkEmail: @Sendable (_ token: String, _ email: String, _ code: String) async throws -> [SignInMethod]
    public var unlink: @Sendable (_ token: String, _ provider: SignInMethod.Provider) async throws -> [SignInMethod]

    public init(signInWithApple: @escaping @Sendable (_ credential: AppleCredential) async throws -> SignedInAccount,
                signInWithGoogle: @escaping @Sendable (_ credential: GoogleCredential) async throws -> SignedInAccount,
                sendEmailCode: @escaping @Sendable (_ email: String) async throws -> Void,
                signInWithEmail: @escaping @Sendable (_ email: String, _ code: String) async throws -> SignedInAccount,
                me: @escaping @Sendable (_ token: String) async throws -> Account,
                signOut: @escaping @Sendable (_ token: String) async throws -> Void,
                deleteAccount: @escaping @Sendable (_ token: String) async throws -> Void,
                linkApple: @escaping @Sendable (_ token: String, _ credential: AppleCredential) async throws -> [SignInMethod],
                linkGoogle: @escaping @Sendable (_ token: String, _ credential: GoogleCredential) async throws -> [SignInMethod],
                sendLinkEmailCode: @escaping @Sendable (_ token: String, _ email: String) async throws -> Void,
                linkEmail: @escaping @Sendable (_ token: String, _ email: String, _ code: String) async throws -> [SignInMethod],
                unlink: @escaping @Sendable (_ token: String, _ provider: SignInMethod.Provider) async throws -> [SignInMethod]) {
        self.signInWithApple = signInWithApple
        self.signInWithGoogle = signInWithGoogle
        self.sendEmailCode = sendEmailCode
        self.signInWithEmail = signInWithEmail
        self.me = me
        self.signOut = signOut
        self.deleteAccount = deleteAccount
        self.linkApple = linkApple
        self.linkGoogle = linkGoogle
        self.sendLinkEmailCode = sendLinkEmailCode
        self.linkEmail = linkEmail
        self.unlink = unlink
    }
}

// MARK: - AuthAPIError

public enum AuthAPIError: Error, Equatable {
    case unauthorized
    case forbidden
    case rejected
    case unavailable
    case offline
    /// Another account signs in with this address: sign in that way, then connect this method in Settings.
    case emailInUse
    /// Another account already signs in this way.
    case alreadyLinkedElsewhere
    /// The account keeps at least one way to sign in.
    case lastMethod
}

extension AuthAPIManager {
    public static func live(makeClient: @escaping @Sendable ([any ClientMiddleware]) -> Client) -> AuthAPIManager {
        @Sendable
        func client(_ token: String?) -> Client {
            makeClient(token.map { [BearerTokenMiddleware(token: $0)] } ?? [])
        }

        return AuthAPIManager(
            signInWithApple: { credential in
                let body = Components.Schemas.SignInWithAppleRequest(
                    idToken: credential.identityToken,
                    nonce: credential.rawNonce,
                    givenName: credential.givenName.nonEmpty,
                    familyName: credential.familyName.nonEmpty,
                    authorizationCode: credential.authorizationCode.nonEmpty,
                )
                let session = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(nil).signInWithApple(body: .json(body)).ok.body.json.data
                }
                return SignedInAccount(token: session.token, account: Account(session.user))
            },
            signInWithGoogle: { credential in
                let body = Components.Schemas.SignInWithGoogleRequest(idToken: credential.idToken, nonce: credential.rawNonce)
                let session = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(nil).signInWithGoogle(body: .json(body)).ok.body.json.data
                }
                return SignedInAccount(token: session.token, account: Account(session.user))
            },
            sendEmailCode: { email in
                _ = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(nil).sendEmailSignInCode(body: .json(.init(email: email)))
                }
            },
            signInWithEmail: { email, code in
                let session = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(nil).signInWithEmail(body: .json(.init(email: email, code: code))).ok.body.json.data
                }
                return SignedInAccount(token: session.token, account: Account(session.user))
            },
            me: { token in
                try await Account(withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).getMe().ok.body.json.data
                })
            },
            signOut: { token in
                _ = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).signOut().ok
                }
            },
            deleteAccount: { token in
                _ = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).deleteMe().ok
                }
            },
            linkApple: { token, credential in
                let body = Components.Schemas.LinkAppleRequest(
                    idToken: credential.identityToken,
                    nonce: credential.rawNonce,
                    authorizationCode: credential.authorizationCode.nonEmpty,
                )
                return try await methods(withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).linkApple(body: .json(body)).ok.body.json.data
                })
            },
            linkGoogle: { token, credential in
                try await methods(withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).linkGoogle(body: .json(.init(idToken: credential.idToken))).ok.body.json.data
                })
            },
            sendLinkEmailCode: { token, email in
                _ = try await withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).sendLinkEmailCode(body: .json(.init(email: email)))
                }
            },
            linkEmail: { token, email, code in
                try await methods(withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).linkEmail(body: .json(.init(email: email, code: code))).ok.body.json.data
                })
            },
            unlink: { token, provider in
                try await methods(withAPIFailures(offline: AuthAPIError.offline, AuthAPIError.init) {
                    try await client(token).unlinkSignInMethod(path: .init(provider: .init(provider))).ok.body.json.data
                })
            },
        )
    }

    private static func methods(_ data: Components.Schemas.SignInMethodsResponse.DataPayload) -> [SignInMethod] {
        data.signInMethods.map(SignInMethod.init)
    }

    public static let preview = AuthAPIManager(
        signInWithApple: { _ in SignedInAccount(token: "preview-token", account: .preview) },
        signInWithGoogle: { _ in SignedInAccount(token: "preview-token", account: .preview) },
        sendEmailCode: { _ in },
        signInWithEmail: { _, _ in SignedInAccount(token: "preview-token", account: .preview) },
        me: { _ in .preview },
        signOut: { _ in },
        deleteAccount: { _ in },
        linkApple: { _, _ in Account.preview.signInMethods ?? [] },
        linkGoogle: { _, _ in (Account.preview.signInMethods ?? []) + [SignInMethod(provider: .google, email: nil)] },
        sendLinkEmailCode: { _, _ in },
        linkEmail: { _, email, _ in (Account.preview.signInMethods ?? []) + [SignInMethod(provider: .email, email: email)] },
        unlink: { _, provider in (Account.preview.signInMethods ?? []).filter { $0.provider != provider } },
    )
}

extension AuthAPIError {
    fileprivate init(_ failure: APIFailure) {
        switch failure.error?.code {
        case .emailInUse:
            self = .emailInUse
            return

        case .alreadyLinkedElsewhere:
            self = .alreadyLinkedElsewhere
            return

        case .lastMethod:
            self = .lastMethod
            return

        default:
            break
        }
        switch failure.status {
        case 401: self = .unauthorized
        case 403: self = .forbidden
        case 429, 500...: self = .unavailable
        default: self = .rejected
        }
    }
}

extension Account {
    init(_ me: Components.Schemas.Me) {
        let role: Role =
            switch me.role {
            case .user: .user
            case .editor: .editor
            case .admin: .admin
            }
        self.init(
            id: me.id,
            name: me.name,
            email: me.email,
            role: role,
            createdAt: me.createdAt,
            pushIdentity: me.pushIdentity,
            curatorInvite: me.curatorInvite
                .map { CuratorCity(cityID: $0.cityId, cityName: $0.cityName, spotsOnMap: $0.spotsOnMap) },
            curatorProgress: me.curatorProgress.map {
                CuratorProgress(
                    city: CuratorCity(cityID: $0.cityId, cityName: $0.cityName, spotsOnMap: $0.spotsOnMap),
                    needed: $0.needed,
                )
            },
            signInMethods: me.signInMethods?.map(SignInMethod.init),
        )
    }
}

extension SignInMethod {
    init(_ method: Components.Schemas.SignInMethod) {
        let provider: Provider =
            switch method.provider {
            case .apple: .apple
            case .google: .google
            case .email: .email
            }
        self.init(provider: provider, email: method.email)
    }
}

extension Components.Schemas.SignInProvider {
    init(_ provider: SignInMethod.Provider) {
        switch provider {
        case .apple: self = .apple
        case .google: self = .google
        case .email: self = .email
        }
    }
}

extension String? {
    /// Apple sends empty name components for people who removed their name; the API wants them absent.
    fileprivate var nonEmpty: String? {
        self?.isEmpty == false ? self : nil
    }
}
