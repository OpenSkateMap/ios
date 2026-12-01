public import Foundation
public import SQLiteData

/// The last check the account made of a spot on this device, so the spot doesn't ask again for a week.
@Table("my_spot_check")
public struct MySpotCheck: Equatable, Sendable {
    @Column(primaryKey: true)
    public let spotID: String
    public var accountID: String
    public var answer: SpotCheckAnswer
    public var checkedAt: Date

    public init(spotID: String, accountID: String, answer: SpotCheckAnswer, checkedAt: Date) {
        self.spotID = spotID
        self.accountID = accountID
        self.answer = answer
        self.checkedAt = checkedAt
    }
}
