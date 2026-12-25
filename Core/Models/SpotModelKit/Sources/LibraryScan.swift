public import Foundation
public import SQLiteData

/// Where the last finished library scan left off: the next one looks only at what changed since, unless the account,
/// access changed, or a spot it matched against moved or went.
@Table("library_scan")
public struct LibraryScan: Equatable, Sendable {
    public static let rowID = 1

    public let id: Int
    /// The account the scan ran for: another account's cursor is never resumed.
    public var account: String
    /// An archived `PHPersistentChangeToken`.
    public var changeToken: Data?
    public var isLimited: Bool
    public var spotsDigest: String
    public var scannedAt: Date

    public init(id: Int = LibraryScan.rowID,
                account: String,
                changeToken: Data?,
                isLimited: Bool,
                spotsDigest: String,
                scannedAt: Date) {
        self.id = id
        self.account = account
        self.changeToken = changeToken
        self.isLimited = isLimited
        self.spotsDigest = spotsDigest
        self.scannedAt = scannedAt
    }
}
