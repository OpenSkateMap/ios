import AccountKit
import AnalyticsKit

extension AnalyticsEvent.SignInStep {
    /// How an Apple or Google sign-in ended; nil once signed in.
    init?(endingIn phase: AuthSession.Phase) {
        switch phase {
        case .signedOut(let notice?): self = .failed(reason: String(describing: notice))
        case .signedOut(nil): self = .canceled
        case .signingIn, .signedIn: return nil
        }
    }

    /// Nil when the sheet was closed mid-request.
    init?(emailError error: any Error) {
        switch error {
        case is CancellationError: return nil
        case let error as AuthAPIError: self = .failed(reason: String(describing: error))
        // INVARIANT: Only the type: another error's description can carry the request, address included.
        default: self = .failed(reason: String(describing: type(of: error)))
        }
    }
}
