public import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

// MARK: - GoogleSignInManager

/// Google's OAuth for native apps: the browser sheet with PKCE, then the code exchanged on the device for an ID token.
public struct GoogleSignInManager: Sendable {
    public var signIn: @Sendable () async throws -> GoogleCredential

    public init(signIn: @escaping @Sendable () async throws -> GoogleCredential) {
        self.signIn = signIn
    }
}

// MARK: - GoogleCredential

public struct GoogleCredential: Equatable, Sendable {
    public var idToken: String
    public var rawNonce: String

    public init(idToken: String, rawNonce: String) {
        self.idToken = idToken
        self.rawNonce = rawNonce
    }
}

// MARK: - GoogleSignInError

public enum GoogleSignInError: Error, Equatable {
    case canceled
    /// The build has no Google client id (`GOOGLE_IOS_CLIENT_ID`).
    case notConfigured
    case failed
}

extension GoogleSignInManager {
    // swiftlint:disable force_unwrapping - literal https URLs always parse
    private static let authorizationURL = URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!
    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    // swiftlint:enable force_unwrapping
    private static let clientIDSuffix = ".apps.googleusercontent.com"

    /// `clientID` is the iOS client from Google Cloud, `<number>-<id>.apps.googleusercontent.com`.
    public static func live(clientID: String?) -> GoogleSignInManager {
        GoogleSignInManager { @MainActor in
            // INVARIANT: Google's client ids start with the project number; the placeholder doesn't.
            guard let clientID, clientID.hasSuffix(clientIDSuffix), clientID.first?.isNumber == true else {
                throw GoogleSignInError.notConfigured
            }
            // SOURCE: Google's iOS clients redirect to the reversed client id (developers.google.com/identity/protocols/oauth2/native-app).
            let scheme = "com.googleusercontent.apps." + clientID.dropLast(clientIDSuffix.count)
            let redirectURI = "\(scheme):/oauth2redirect"
            let verifier = Nonce.random(length: 64)
            let state = Nonce.random()
            let nonce = Nonce.random()

            var components = URLComponents(url: authorizationURL, resolvingAgainstBaseURL: false)
            components?.queryItems = [
                URLQueryItem(name: "client_id", value: clientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "openid email profile"),
                URLQueryItem(name: "code_challenge", value: codeChallenge(for: verifier)),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "nonce", value: nonce),
                URLQueryItem(name: "prompt", value: "select_account"),
            ]
            guard let url = components?.url else {
                throw GoogleSignInError.failed
            }
            let callback = try await GoogleAuthorizationFlow().perform(url: url, scheme: String(scheme))
            let code = try authorizationCode(from: callback, state: state)
            let idToken = try await exchange(code: code, clientID: clientID, redirectURI: redirectURI, verifier: verifier)
            return GoogleCredential(idToken: idToken, rawNonce: nonce)
        }
    }

    public static let preview = GoogleSignInManager {
        GoogleCredential(idToken: "preview-google-id-token", rawNonce: Nonce.random())
    }

    static func codeChallenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func authorizationCode(from callback: URL, state: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }
        if value("error") == "access_denied" {
            throw GoogleSignInError.canceled
        }
        guard value("state") == state, let code = value("code"), !code.isEmpty else {
            throw GoogleSignInError.failed
        }
        return code
    }

    private static func exchange(code: String, clientID: String, redirectURI: String, verifier: String) async throws -> String {
        struct TokenResponse: Decodable {
            let idToken: String

            enum CodingKeys: String, CodingKey {
                case idToken = "id_token"
            }
        }

        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code_verifier", value: verifier),
        ]
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw AuthAPIError.offline
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let token = try? JSONDecoder().decode(TokenResponse.self, from: data) else {
            throw GoogleSignInError.failed
        }
        return token.idToken
    }
}

// MARK: - GoogleAuthorizationFlow

@MainActor
private final class GoogleAuthorizationFlow: NSObject {

    // MARK: Properties

    private var session: ASWebAuthenticationSession?

    // MARK: Functions

    func perform(url: URL, scheme: String) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let session = ASWebAuthenticationSession(url: url, callback: .customScheme(scheme)) { callback, error in
                    if let callback {
                        continuation.resume(returning: callback)
                    } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                        continuation.resume(throwing: GoogleSignInError.canceled)
                    } else {
                        continuation.resume(throwing: GoogleSignInError.failed)
                    }
                }
                session.presentationContextProvider = self
                self.session = session
                if !session.start() {
                    self.session = nil
                    continuation.resume(throwing: GoogleSignInError.failed)
                }
            }
        } onCancel: {
            Task { @MainActor in self.session?.cancel() }
        }
    }
}

// MARK: ASWebAuthenticationPresentationContextProviding

extension GoogleAuthorizationFlow: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        .foreground()
    }
}
