import CoreLocation
import Foundation
import SpotModelKit
import SQLiteData

// MARK: - ClosestSpotsRequest

/// The few spots nearest to where the person is, demolished ones left out, read from the local index the map draws.
nonisolated struct ClosestSpotsRequest: FetchKeyRequest, Hashable {

    // MARK: Nested Types

    struct Origin: Hashable, Sendable {
        var latitude: Double
        var longitude: Double
    }

    // MARK: Static Properties

    static let limit = 3

    /// About 55 km, a city and its surroundings.
    private static let reachMeters = 55_000.0

    // MARK: Properties

    let origin: Origin?

    // MARK: Functions

    func fetch(_ db: Database) throws -> [ClosestSpot] {
        guard let origin else {
            return []
        }
        let center = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        let box = CoordinateBox(around: center.coordinate, radiusMeters: Self.reachMeters)
        return try SpotIndex
            .nearest(toLatitude: origin.latitude, longitude: origin.longitude, in: box, limit: Self.limit)
            .where { $0.condition.neq(SpotCondition.demolished) }
            .fetchAll(db)
            .map { spot in
                ClosestSpot(
                    spot: spot,
                    distanceMeters: Int(center.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude))),
                )
            }
    }
}

// MARK: - ClosestSpot

nonisolated struct ClosestSpot: Identifiable, Equatable, Sendable {
    var id: SpotIndex.ID {
        spot.id
    }

    let spot: SpotIndex
    let distanceMeters: Int
}
