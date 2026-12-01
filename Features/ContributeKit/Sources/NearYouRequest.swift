import CoreLocation
import Foundation
import SpotModelKit
import SQLiteData

// MARK: - NearYouRequest

/// The public spots around a point that photos would help most: those without a photo first, then the nearest, leaving
/// out spots the person already has an edit on its way or waiting for. Eligibility and order are SQL's, before the limit.
nonisolated struct NearYouRequest: FetchKeyRequest, Hashable {

    // MARK: Nested Types

    struct Origin: Hashable, Sendable {
        var latitude: Double
        var longitude: Double
        /// Where the person is, rather than where they last looked at the map: only then is a distance theirs.
        var measuresDistance: Bool

        /// To about 100 m, so a fix that moves a few metres doesn't reload the list.
        static func rounded(latitude: Double, longitude: Double, measuresDistance: Bool) -> Origin {
            Origin(
                latitude: (latitude * 1000).rounded() / 1000,
                longitude: (longitude * 1000).rounded() / 1000,
                measuresDistance: measuresDistance,
            )
        }
    }

    // MARK: Static Properties

    static let limit = 20

    /// About 55 km, a city and its surroundings.
    private static let reachMeters = 55_000.0

    // MARK: Properties

    let origin: Origin?

    // MARK: Static Functions

    /// Public, standing spots within `meters`, without the person's unsent edit or one a curator hasn't decided (a
    /// pending submission with a spot is an edit).
    static func open(latitude: Double, longitude: Double, meters: Double, in db: Database) throws -> Where<SpotIndex> {
        let unsent = try SubmissionDraft.where { $0.editsSpotID.isNot(nil) }.select(\.editsSpotID).fetchAll(db)
        let waiting = try MySubmission
            .where { $0.status.eq(SubmissionStatus.pending) && $0.spotID.isNot(nil) }
            .select(\.spotID)
            .fetchAll(db)
        let edited = Array(Set((unsent + waiting).compactMap(\.self)))
        return SpotsAround
            .publicStanding(latitude: latitude, longitude: longitude, meters: meters)
            .where { !$0.id.in(edited) }
    }

    // MARK: Functions

    func fetch(_ db: Database) throws -> NearYou {
        guard let origin else {
            return NearYou()
        }
        let latitude = origin.latitude
        let longitude = origin.longitude
        let open = try Self.open(latitude: latitude, longitude: longitude, meters: Self.reachMeters, in: db)
        let picked = try open
            .order { ($0.coverKey.isNot(nil), SpotsAround.squaredDistance($0, latitude: latitude, longitude: longitude)) }
            .limit(Self.limit)
            .fetchAll(db)
        let nearestCityID = try open
            .order { SpotsAround.squaredDistance($0, latitude: latitude, longitude: longitude) }
            .limit(1)
            .select(\.cityID)
            .fetchOne(db)
        let city = try nearestCityID?.flatMap { id in try City.find(id).fetchOne(db) }
        return NearYou(
            spots: picked.map { spot in
                NearYou.Spot(
                    spot: spot,
                    distanceMeters: origin.measuresDistance ? SpotsAround.meters(from: latitude, longitude, to: spot) : nil,
                    ask: NearYou.Ask(spot),
                )
            },
            cityName: city?.localizedName,
            hasOrigin: true,
        )
    }

}

// MARK: - NearYou

nonisolated struct NearYou: Equatable, Sendable {
    struct Spot: Identifiable, Equatable, Sendable {
        var id: SpotIndex.ID {
            spot.id
        }

        let spot: SpotIndex
        let distanceMeters: Int?
        let ask: Ask?
    }

    /// The one true thing a card says about what the spot is missing, the most useful first.
    enum Ask: CaseIterable, Equatable, Sendable {
        case noPhoto
        case onePhoto
        case noObstacles

        init?(_ spot: SpotIndex) {
            if spot.coverKey == nil {
                self = .noPhoto
            } else if spot.photoCount == 1 {
                self = .onePhoto
            } else if spot.obstacles.isEmpty {
                self = .noObstacles
            } else {
                return nil
            }
        }
    }

    var spots = [Spot]()
    /// The city of the nearest spot.
    var cityName: String?
    /// Whether there was anywhere to look around: without it there's no "around here" to say anything about.
    var hasOrigin = false
}
