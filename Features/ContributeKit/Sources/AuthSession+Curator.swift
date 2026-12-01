import AccountKit

extension AuthSession {
    var account: Account? {
        guard case .signedIn(let account) = phase else {
            return nil
        }
        return account
    }

    var isCurator: Bool {
        guard case .signedIn(let account) = phase else {
            return false
        }
        return account.role != .user
    }

    var isAdmin: Bool {
        guard case .signedIn(let account) = phase else {
            return false
        }
        return account.role == .admin
    }
}
