public import Foundation
public import SQLiteData

/// A photo in the person's library taken at a spot: the best one per spot and day of shooting, for the account it was
/// found and decided under (another account's rows are never read, and the next scan deletes them).
@Table("library_match")
public struct LibraryMatch: Identifiable, Equatable, Sendable {
    /// Never a gallery's digest: the match wasn't compared with the spot's photos and is checked again.
    public static let unchecked = "?"

    public let id: String
    public var account: String
    /// The asset's PhotoKit local identifier.
    public var assetID: String
    public var spotID: String
    /// The day it was taken in the device's calendar, `yyyy-MM-dd`.
    public var day: String
    public var takenAt: Date
    public var distanceMeters: Double
    /// Higher is likelier a shot of the spot; only compared between matches.
    public var score: Double
    public var state: LibraryMatchState
    /// The spot's photo keys this match was checked against, sorted and joined (`unchecked` when its gallery couldn't be
    /// read whole): when the spot's photos differ from these, the match is checked again, so a card goes once its photo
    /// is on the spot.
    public var spotPhotos: String

    public init(account: String,
                assetID: String,
                spotID: String,
                day: String,
                takenAt: Date,
                distanceMeters: Double,
                score: Double,
                state: LibraryMatchState = .new,
                spotPhotos: String = "") {
        id = Self.id(spotID: spotID, day: day)
        self.account = account
        self.assetID = assetID
        self.spotID = spotID
        self.day = day
        self.takenAt = takenAt
        self.distanceMeters = distanceMeters
        self.score = score
        self.state = state
        self.spotPhotos = spotPhotos
    }

    public static func id(spotID: String, day: String) -> String {
        "\(spotID)/\(day)"
    }
}
