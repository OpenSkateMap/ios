public enum SignedOutNotice: Equatable, Sendable {
    case appleSignInFailed
    case googleSignInFailed
    /// Another account signs in with this Google address.
    case emailInUse
    case offline
    case signInRejected
    case serverUnavailable
    case sessionExpired
    case accountDisabled
    case accountDeleted
}
