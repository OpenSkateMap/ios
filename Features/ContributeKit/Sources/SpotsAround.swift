import CoreLocation
import Foundation
import SpotModelKit
import SQLiteData

// MARK: - SpotsAround

/// Public, standing spots around a point, by distance on a flat map scaled for its latitude, filtered in SQL so a limit
/// counts only spots that qualify.
nonisolated enum SpotsAround {

    // MARK: Static Properties

    private static let metresPerDegree = 111_320.0

    // MARK: Static Functions

    /// The box `meters` around a point; east and west widen with the latitude.
    static func box(latitude: Double, longitude: Double, meters: Double) -> CoordinateBox {
        let reach = meters / metresPerDegree
        let east = reach / max(cos(latitude * .pi / 180), 0.1)
        return CoordinateBox(south: latitude - reach, west: longitude - east, north: latitude + reach, east: longitude + east)
    }

    /// Public and not demolished, in the box `meters` around the point and within `meters` of it.
    static func publicStanding(latitude: Double, longitude: Double, meters: Double) -> Where<SpotIndex> {
        let reach = meters / metresPerDegree
        return SpotIndex
            .within(box(latitude: latitude, longitude: longitude, meters: meters))
            .where { !$0.isPrivate && $0.condition.neq(SpotCondition.demolished) }
            .where { squaredDistance($0, latitude: latitude, longitude: longitude).lte(reach * reach) }
    }

    /// In degrees of latitude, squared: enough to order by and to compare with a radius.
    static func squaredDistance(_ spot: SpotIndex.TableColumns,
                                latitude: Double,
                                longitude: Double) -> some QueryExpression<Double> {
        let scale = cos(latitude * .pi / 180)
        return #sql(
            """
            (\(spot.latitude) - \(latitude)) * (\(spot.latitude) - \(latitude)) \
            + (\(spot.longitude) - \(longitude)) * \(scale) * (\(spot.longitude) - \(longitude)) * \(scale)
            """,
            as: Double.self,
        )
    }

    static func meters(from latitude: Double, _ longitude: Double, to spot: SpotIndex) -> Int {
        Int(CLLocation(latitude: latitude, longitude: longitude).distance(from: CLLocation(
            latitude: spot.latitude,
            longitude: spot.longitude,
        )))
    }
}
