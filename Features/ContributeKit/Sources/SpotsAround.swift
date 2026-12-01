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

    /// Public and not demolished, in the box `meters` around the point and within `meters` of it.
    static func publicStanding(latitude: Double, longitude: Double, meters: Double) -> Where<SpotIndex> {
        let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let reach = meters / metresPerDegree
        return SpotIndex
            .within(CoordinateBox(around: center, radiusMeters: meters))
            .and(SpotIndex.publicStanding)
            .where { squaredDistance($0, latitude: latitude, longitude: longitude).lte(reach * reach) }
    }

    /// In degrees of latitude, squared: enough to order by and to compare with a radius. The longitudes' difference
    /// takes the short way round, across the antimeridian too.
    static func squaredDistance(_ spot: SpotIndex.TableColumns,
                                latitude: Double,
                                longitude: Double) -> some QueryExpression<Double> {
        let scale = cos(latitude * .pi / 180)
        let east = #sql("\(spot.longitude) - \(longitude)", as: Double.self)
        let wrapped = #sql(
            "CASE WHEN \(east) > 180 THEN \(east) - 360 WHEN \(east) < -180 THEN \(east) + 360 ELSE \(east) END",
            as: Double.self,
        )
        return #sql(
            """
            (\(spot.latitude) - \(latitude)) * (\(spot.latitude) - \(latitude)) \
            + (\(wrapped)) * \(scale) * (\(wrapped)) * \(scale)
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
