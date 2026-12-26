import AuthenticationServices
import CustomDump
import Foundation
import Synchronization
import Testing
@testable import AccountKit

// MARK: - AuthSessionTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AuthSessionTests {
    @Test
    func `signing in with Apple stores the session and signs in`() async throws {
        let calls = Calls()
        let keychain = KeychainManager.inMemory()
        let session = AuthSession(
            apple: AppleSignInManager { .skater },
            google: .unused,
            api: .stub(signInWithApple: { credential in
                calls.record("signIn \(credential.identityToken) \(credential.rawNonce)")
                return SignedInAccount(token: "skater-token", account: .skater)
            }),
            keychain: keychain,
            endAccountScope: { },
        )

        await session.signInWithApple()

        expectNoDifference(session.phase, .signedIn(.skater))
        expectNoDifference(calls.values, ["signIn apple-identity-token raw-nonce-0123456789"])
        expectNoDifference(try stored(in: keychain), .skater)
    }

    @Test
    func `closing Apple's sheet returns to signed out with no notice and no API call`() async {
        let calls = Calls()
        let session = AuthSession(
            apple: AppleSignInManager { throw AppleSignInError.canceled },
            google: .unused,
            api: .stub(signInWithApple: { _ in
                calls.record("signIn")
                return .skater
            }),
            keychain: .inMemory(),
            endAccountScope: { },
        )

        await session.signInWithApple()

        expectNoDifference(session.phase, .signedOut(notice: nil))
        expectNoDifference(calls.values, [])
    }

    @Test
    func `a failed sign-in returns to signed out with a notice that says why`() async {
        let appleFails = AuthSession(
            apple: AppleSignInManager { throw AppleSignInError.failed(code: 1000) },
            google: .unused,
            api: .stub(),
            keychain: .inMemory(),
            endAccountScope: { },
        )
        let offline = AuthSession(
            apple: AppleSignInManager { .skater },
            google: .unused,
            api: .stub(signInWithApple: { _ in throw AuthAPIError.offline }),
            keychain: .inMemory(),
            endAccountScope: { },
        )

        await appleFails.signInWithApple()
        await offline.signInWithApple()

        expectNoDifference(appleFails.phase, .signedOut(notice: .appleSignInFailed))
        expectNoDifference(offline.phase, .signedOut(notice: .offline))
    }

    @Test
    func `a session left from an earlier install is dropped once; later launches keep theirs`() throws {
        let defaults = try #require(UserDefaults(suiteName: "AuthSessionTests.\(UUID().uuidString)"))
        let reinstalled = KeychainManager.storing(.skater)

        AuthSession.forgetSessionFromEarlierInstall(keychain: reinstalled, defaults: defaults)
        let first = AuthSession(apple: .unused, google: .unused, api: .stub(), keychain: reinstalled, endAccountScope: { })
        let later = KeychainManager.storing(.skater)
        AuthSession.forgetSessionFromEarlierInstall(keychain: later, defaults: defaults)
        let second = AuthSession(apple: .unused, google: .unused, api: .stub(), keychain: later, endAccountScope: { })

        expectNoDifference(first.phase, .signedOut(notice: nil))
        expectNoDifference(second.phase, .signedIn(.skater))
    }

    @Test
    func `a stored session is restored signed in before any network call`() {
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(),
            keychain: .storing(.skater),
            endAccountScope: { },
        )

        expectNoDifference(session.phase, .signedIn(.skater))
    }

    @Test
    func `a session the Keychain can't read now is kept for a later launch; one that doesn't decode is dropped`() {
        let deleted = Calls()
        let locked = KeychainManager(
            load: { _ in throw KeychainError(status: errSecInteractionNotAllowed) },
            save: { _, _ in },
            delete: { key in deleted.record(key) },
        )
        let garbled = KeychainManager.inMemory([AuthSession.storageKey: Data("not json".utf8)])

        let unreadable = AuthSession(apple: .unused, google: .unused, api: .stub(), keychain: locked, endAccountScope: { })
        let undecodable = AuthSession(apple: .unused, google: .unused, api: .stub(), keychain: garbled, endAccountScope: { })

        expectNoDifference(unreadable.phase, .signedOut(notice: nil))
        expectNoDifference(deleted.values, [])
        expectNoDifference(undecodable.phase, .signedOut(notice: nil))
        expectNoDifference(try? garbled.load(AuthSession.storageKey), .some(nil))
    }

    @Test
    func `refreshing replaces the stored account with the server's`() async throws {
        let renamed = Account(
            id: Account.skater.id,
            name: "Renamed Skater",
            email: Account.skater.email,
            role: .editor,
            createdAt: Account.skater.createdAt,
        )
        let keychain = KeychainManager.storing(.skater)
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(me: { token in
                #expect(token == SignedInAccount.skater.token)
                return renamed
            }),
            keychain: keychain,
            endAccountScope: { },
        )

        await session.refreshAccount()

        expectNoDifference(session.phase, .signedIn(renamed))
        expectNoDifference(try stored(in: keychain)?.account, renamed)
    }

    @Test
    func `a 401 from the API signs out locally and clears the stored session`() async throws {
        let scopeResets = Calls()
        let keychain = KeychainManager.storing(.skater)
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(me: { _ in throw AuthAPIError.unauthorized }),
            keychain: keychain,
            endAccountScope: { scopeResets.record("reset") },
        )

        await session.refreshAccount()

        expectNoDifference(session.phase, .signedOut(notice: .sessionExpired))
        expectNoDifference(try stored(in: keychain), nil)
        expectNoDifference(scopeResets.values, ["reset"])
    }

    @Test
    func `an offline refresh keeps the stored account`() async throws {
        let keychain = KeychainManager.storing(.skater)
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(me: { _ in throw AuthAPIError.offline }),
            keychain: keychain,
            endAccountScope: { },
        )

        await session.refreshAccount()

        expectNoDifference(session.phase, .signedIn(.skater))
        expectNoDifference(try stored(in: keychain), .skater)
    }

    @Test
    func `signing out clears the token, resets the account scope and tells the server`() async throws {
        let calls = Calls()
        let keychain = KeychainManager.storing(.skater)
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(signOut: { token in calls.record("signOut \(token)") }),
            keychain: keychain,
            endAccountScope: { calls.record("reset scope") },
        )

        await session.signOut()

        expectNoDifference(session.phase, .signedOut(notice: nil))
        expectNoDifference(try stored(in: keychain), nil)
        expectNoDifference(calls.values, ["reset scope", "signOut skater-token"])
    }

    @Test
    func `signing out works offline`() async throws {
        let keychain = KeychainManager.storing(.skater)
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(signOut: { _ in throw AuthAPIError.offline }),
            keychain: keychain,
            endAccountScope: { },
        )

        await session.signOut()

        expectNoDifference(session.phase, .signedOut(notice: nil))
        expectNoDifference(try stored(in: keychain), nil)
    }

    @Test
    func `deleting the account deletes it on the server, then signs out`() async throws {
        let calls = Calls()
        let keychain = KeychainManager.storing(.skater)
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(deleteAccount: { token in calls.record("delete \(token)") }),
            keychain: keychain,
            endAccountScope: { },
        )

        try await session.deleteAccount()

        expectNoDifference(calls.values, ["delete skater-token"])
        expectNoDifference(session.phase, .signedOut(notice: .accountDeleted))
        expectNoDifference(try stored(in: keychain), nil)
    }

    @Test
    func `a failed deletion keeps the account signed in`() async throws {
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(deleteAccount: { _ in throw AuthAPIError.unavailable }),
            keychain: .storing(.skater),
            endAccountScope: { },
        )

        await #expect(throws: AuthAPIError.unavailable) {
            try await session.deleteAccount()
        }
        expectNoDifference(session.phase, .signedIn(.skater))
    }

    @Test
    func `a revoked or deleted Apple ID ends the session on refresh and signs out on the server`() async throws {
        for appleState in [ASAuthorizationAppleIDProvider.CredentialState.revoked, .notFound] {
            let calls = Calls()
            let keychain = KeychainManager.storing(.skater)
            let session = AuthSession(
                apple: .checking { userID in
                    calls.record("check \(userID)")
                    return appleState
                },
                google: .unused,
                api: .stub(signOut: { token in calls.record("signOut \(token)") }),
                keychain: keychain,
                endAccountScope: { calls.record("reset scope") },
            )

            await session.refreshAccount()

            expectNoDifference(session.phase, .signedOut(notice: .sessionExpired))
            expectNoDifference(try stored(in: keychain), nil)
            expectNoDifference(calls.values, ["check apple-user-1", "reset scope", "signOut skater-token"])
        }
    }

    @Test
    func `an Apple ID that is still authorized, or whose state can't be read, keeps the session`() async {
        let authorized = AuthSession(
            apple: .checking { _ in .authorized },
            google: .unused,
            api: .stub(me: { _ in .skater }),
            keychain: .storing(.skater),
            endAccountScope: { },
        )
        let unreadable = AuthSession(
            apple: .checking { _ in throw ASAuthorizationError(.failed) },
            google: .unused,
            api: .stub(me: { _ in .skater }),
            keychain: .storing(.skater),
            endAccountScope: { },
        )

        await authorized.refreshAccount()
        await unreadable.refreshAccount()

        expectNoDifference(authorized.phase, .signedIn(.skater))
        expectNoDifference(unreadable.phase, .signedIn(.skater))
    }

    @Test
    func `a session stored without an Apple ID isn't checked`() async {
        let calls = Calls()
        let session = AuthSession(
            apple: .checking { userID in
                calls.record("check \(userID)")
                return .revoked
            },
            google: .unused,
            api: .stub(me: { _ in .skater }),
            keychain: .storing(SignedInAccount(token: "skater-token", account: .skater)),
            endAccountScope: { },
        )

        await session.refreshAccount()

        expectNoDifference(session.phase, .signedIn(.skater))
        expectNoDifference(calls.values, [])
    }

    @Test
    func `Apple's revocation notice checks the credential at once`() async {
        let revocations = AsyncStream<Void>.makeStream()
        let signedOut = AsyncStream<Void>.makeStream()
        let session = AuthSession(
            apple: AppleSignInManager(
                signIn: unusedSignIn,
                credentialState: { _ in .revoked },
                revocations: { revocations.stream },
            ),
            google: .unused,
            api: .stub(signOut: { _ in signedOut.continuation.yield() }),
            keychain: .storing(.skater),
            endAccountScope: { },
        )

        revocations.continuation.yield()
        for await _ in signedOut.stream {
            break
        }

        expectNoDifference(session.phase, .signedOut(notice: .sessionExpired))
    }

    @Test
    func `signing in with Google stores the session; an address another account uses says how to get in`() async throws {
        let keychain = KeychainManager.inMemory()
        let signsIn = AuthSession(
            apple: .unused,
            google: GoogleSignInManager { GoogleCredential(idToken: "google-id-token", rawNonce: "raw-nonce-0123456789") },
            api: .stub(signInWithGoogle: { credential in
                #expect(credential.idToken == "google-id-token")
                return SignedInAccount(token: "skater-token", account: .skater)
            }),
            keychain: keychain,
            endAccountScope: { },
        )
        let inUse = AuthSession(
            apple: .unused,
            google: GoogleSignInManager { GoogleCredential(idToken: "google-id-token", rawNonce: "raw-nonce-0123456789") },
            api: .stub(signInWithGoogle: { _ in throw AuthAPIError.emailInUse }),
            keychain: .inMemory(),
            endAccountScope: { },
        )
        let closed = AuthSession(
            apple: .unused,
            google: GoogleSignInManager { throw GoogleSignInError.canceled },
            api: .stub(),
            keychain: .inMemory(),
            endAccountScope: { },
        )

        await signsIn.signInWithGoogle()
        await inUse.signInWithGoogle()
        await closed.signInWithGoogle()

        expectNoDifference(signsIn.phase, .signedIn(.skater))
        expectNoDifference(try stored(in: keychain)?.token, "skater-token")
        expectNoDifference(inUse.phase, .signedOut(notice: .emailInUse))
        expectNoDifference(closed.phase, .signedOut(notice: nil))
    }

    @Test
    func `a wrong email code throws to the sheet and leaves no notice`() async {
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(signInWithEmail: { _, _ in throw AuthAPIError.rejected }),
            keychain: .inMemory(),
            endAccountScope: { },
        )

        await #expect(throws: AuthAPIError.rejected) {
            try await session.signInWithEmail("skater@example.com", code: "000000")
        }

        expectNoDifference(session.phase, .signedOut(notice: nil))
    }

    @Test
    func `disconnecting Apple keeps the server's methods and stops watching the Apple ID`() async throws {
        let keychain = KeychainManager.storing(.skater)
        let google = SignInMethod(provider: .google, email: "skater@example.com")
        let session = AuthSession(
            apple: .unused,
            google: .unused,
            api: .stub(unlink: { token, provider in
                #expect(token == "skater-token")
                #expect(provider == .apple)
                return [google]
            }),
            keychain: keychain,
            endAccountScope: { },
        )

        try await session.disconnect(.apple)

        var account = Account.skater
        account.signInMethods = [google]
        expectNoDifference(session.phase, .signedIn(account))
        expectNoDifference(try stored(in: keychain), SignedInAccount(token: "skater-token", account: account))
    }

    @Test
    func `a refresh answered after a sign-in method is added keeps that method`() async throws {
        let google = SignInMethod(provider: .google, email: "skater@example.com")
        let (asked, ask) = AsyncStream.makeStream(of: Void.self)
        let (answers, answer) = AsyncStream.makeStream(of: Account.self)
        let session = AuthSession(
            apple: .unused,
            google: GoogleSignInManager { GoogleCredential(idToken: "google-id-token", rawNonce: "raw-nonce-0123456789") },
            api: .stub(
                me: { _ in
                    ask.yield()
                    for await account in answers {
                        return account
                    }
                    throw AuthAPIError.offline
                },
                linkGoogle: { _, _ in [google] },
            ),
            keychain: .storing(.skater),
            endAccountScope: { },
        )

        let refreshing = Task { await session.refreshAccount() }
        var requests = asked.makeAsyncIterator()
        await requests.next()
        try await session.connectGoogle()
        var account = Account.skater
        account.name = "Renamed"
        answer.yield(account)
        await refreshing.value

        account.signInMethods = [google]
        expectNoDifference(session.phase, .signedIn(account))
    }

    @Test
    func `a refused change of sign-in methods ends the session`() async {
        let session = AuthSession(
            apple: .unused,
            google: GoogleSignInManager { GoogleCredential(idToken: "google-id-token", rawNonce: "raw-nonce-0123456789") },
            api: .stub(linkGoogle: { _, _ in throw AuthAPIError.unauthorized }),
            keychain: .storing(.skater),
            endAccountScope: { },
        )

        await #expect(throws: AuthAPIError.unauthorized) {
            try await session.connectGoogle()
        }

        expectNoDifference(session.phase, .signedOut(notice: .sessionExpired))
    }

    private func stored(in keychain: KeychainManager) throws -> SignedInAccount? {
        try keychain.load(AuthSession.storageKey).map { try JSONDecoder().decode(SignedInAccount.self, from: $0) }
    }
}

// MARK: - Fixtures

extension Account {
    static let skater = Account(
        id: "user-1",
        name: "Test Skater",
        email: "skater@privaterelay.appleid.com",
        role: .user,
        createdAt: Date(timeIntervalSince1970: 1_791_590_400),
    )
}

extension SignedInAccount {
    static let skater = SignedInAccount(token: "skater-token", account: .skater, appleUserID: "apple-user-1")
}

extension AppleCredential {
    static let skater = AppleCredential(
        userID: "apple-user-1",
        identityToken: "apple-identity-token",
        rawNonce: "raw-nonce-0123456789",
    )
}

extension AppleSignInManager {
    static let unused = AppleSignInManager(signIn: unusedSignIn)

    typealias CredentialState = ASAuthorizationAppleIDProvider.CredentialState

    static func checking(_ state: @escaping @Sendable (String) async throws -> CredentialState) -> AppleSignInManager {
        AppleSignInManager(signIn: unusedSignIn, credentialState: state, revocations: { AsyncStream { $0.finish() } })
    }
}

@Sendable
func unusedSignIn() throws -> AppleCredential {
    Issue.record("Apple sign-in was not expected")
    throw AppleSignInError.canceled
}

extension AuthAPIManager {
    static func stub(signInWithApple: @escaping @Sendable (AppleCredential) async throws -> SignedInAccount = unexpected,
                     signInWithGoogle: @escaping @Sendable (GoogleCredential) async throws -> SignedInAccount = unexpected,
                     signInWithEmail: @escaping @Sendable (String, String) async throws -> SignedInAccount = unexpected,
                     me: @escaping @Sendable (String) async throws -> Account = unexpected,
                     signOut: @escaping @Sendable (String) async throws -> Void = unexpected,
                     deleteAccount: @escaping @Sendable (String) async throws -> Void = unexpected,
                     linkGoogle: @escaping @Sendable (String, GoogleCredential) async throws -> [SignInMethod] = unexpected,
                     unlink: @escaping @Sendable (String, SignInMethod.Provider) async throws -> [SignInMethod] = unexpected)
        -> AuthAPIManager {
        AuthAPIManager(
            signInWithApple: signInWithApple,
            signInWithGoogle: signInWithGoogle,
            sendEmailCode: unexpected,
            signInWithEmail: signInWithEmail,
            me: me,
            signOut: signOut,
            deleteAccount: deleteAccount,
            linkApple: unexpected,
            linkGoogle: linkGoogle,
            sendLinkEmailCode: unexpected,
            linkEmail: unexpected,
            unlink: unlink,
        )
    }
}

extension GoogleSignInManager {
    static let unused = GoogleSignInManager {
        Issue.record("Unexpected Google sign-in")
        throw GoogleSignInError.failed
    }
}

extension KeychainManager {
    static func storing(_ session: SignedInAccount) -> KeychainManager {
        // swiftformat:disable:next noForceTryInTests
        .inMemory([AuthSession.storageKey: try! JSONEncoder().encode(session)])
    }
}

@Sendable
func unexpected<Input, Output>(_: Input) throws -> Output {
    Issue.record("Unexpected API call")
    throw AuthAPIError.rejected
}

@Sendable
func unexpected<First, Second, Output>(_: First, _: Second) throws -> Output {
    Issue.record("Unexpected API call")
    throw AuthAPIError.rejected
}

@Sendable
func unexpected<First, Second, Third, Output>(_: First, _: Second, _: Third) throws -> Output {
    Issue.record("Unexpected API call")
    throw AuthAPIError.rejected
}

// MARK: - Calls

final class Calls: Sendable {

    // MARK: Computed Properties

    var values: [String] {
        storage.withLock { $0 }
    }

    // MARK: Properties

    private let storage = Mutex<[String]>([])

    // MARK: Functions

    func record(_ call: String) {
        storage.withLock { $0.append(call) }
    }
}
