public import Foundation
public import SQLiteData

/// An application to curate a city the account sent, so Contribute can say it's with the admins; `id` is the account's.
@Table("curator_application_sent")
public struct CuratorApplicationSent: Identifiable, Equatable, Sendable {
    public let id: String
    public var cityID: String
    public var cityName: String
    public var sentAt: Date

    public init(id: String, cityID: String, cityName: String, sentAt: Date) {
        self.id = id
        self.cityID = cityID
        self.cityName = cityName
        self.sentAt = sentAt
    }
}
