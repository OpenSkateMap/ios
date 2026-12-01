import Foundation
import SpotModelKit
import SQLiteData

// MARK: - NextSpotsRequest

/// Spot Submitted's next ask: the nearest public spots without a photo within 5 km of the spot just sent, never the
/// spot itself (the one edited, or the new one once it's published), radius and exclusions applied before the limit.
nonisolated struct NextSpotsRequest: FetchKeyRequest, Hashable {

    // MARK: Static Properties

    static let limit = 2
    static let radiusMeters = 5000.0

    // MARK: Properties

    let latitude: Double
    let longitude: Double
    /// The outbox id of what was just sent: its history row names the new spot once it's published.
    let submissionID: String
    let editedSpotID: String?

    // MARK: Functions

    func fetch(_ db: Database) throws -> [NearYou.Spot] {
        let published = try MySubmission.find(submissionID).select(\.spotID).fetchOne(db) ?? nil
        let sent = [editedSpotID, published].compactMap(\.self)
        return try NearYouRequest
            .open(latitude: latitude, longitude: longitude, meters: Self.radiusMeters, in: db)
            .where { $0.coverKey.is(nil) && !$0.id.in(sent) }
            .order { SpotsAround.squaredDistance($0, latitude: latitude, longitude: longitude) }
            .limit(Self.limit)
            .fetchAll(db)
            .map { spot in
                NearYou.Spot(
                    spot: spot,
                    distanceMeters: SpotsAround.meters(from: latitude, longitude, to: spot),
                    ask: .noPhoto,
                )
            }
    }
}
