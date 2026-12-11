import AccountKit
import Foundation

extension SignedOutNotice {
    var message: String {
        switch self {
        case .appleSignInFailed: SignInKitStrings.SignIn.Notice.appleSignInFailed
        case .googleSignInFailed: SignInKitStrings.SignIn.Notice.googleSignInFailed
        case .emailInUse: SignInKitStrings.SignIn.Notice.emailInUse
        case .offline: SignInKitStrings.SignIn.Notice.offline
        case .signInRejected: SignInKitStrings.SignIn.Notice.signInRejected
        case .serverUnavailable: SignInKitStrings.SignIn.Notice.serverUnavailable
        case .sessionExpired: SignInKitStrings.SignIn.Notice.sessionExpired
        case .accountDisabled: SignInKitStrings.SignIn.Notice.accountDisabled
        case .accountDeleted: SignInKitStrings.SignIn.Notice.accountDeleted
        }
    }

    var isFailure: Bool {
        switch self {
        case .appleSignInFailed, .googleSignInFailed, .emailInUse, .offline, .signInRejected, .serverUnavailable,
             .accountDisabled: true
        case .sessionExpired, .accountDeleted: false
        }
    }
}

extension Error {
    /// The line under the email sheet's failure toast.
    var emailSignInMessage: String? {
        switch self as any Error {
        case AuthAPIError.offline: SignInKitStrings.SignIn.Notice.offline
        case AuthAPIError.unavailable: SignInKitStrings.SignIn.Notice.serverUnavailable
        case AuthAPIError.forbidden: SignInKitStrings.SignIn.Notice.accountDisabled
        case AuthAPIError.emailInUse: SignInKitStrings.SignIn.Email.inUse
        case AuthAPIError.rejected: SignInKitStrings.SignIn.Email.rejected
        default: nil
        }
    }
}
