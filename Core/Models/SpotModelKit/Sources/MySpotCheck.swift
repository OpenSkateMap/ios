public import Foundation
public import SQLiteData

/// The last check the person made of a spot, so the spot doesn't ask again for a week.
@Table("my_spot_check")
public struct MySpotCheck: Equatable, Sendable {
    @Column(primaryKey: true)
    public let spotID: String
    public var answer: String
    public var checkedAt: Date

    public init(spotID: String, answer: String, checkedAt: Date) {
        self.spotID = spotID
        self.answer = answer
        self.checkedAt = checkedAt
    }
}
