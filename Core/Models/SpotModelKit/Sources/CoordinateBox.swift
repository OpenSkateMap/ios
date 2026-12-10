public import CoreLocation

/// `west > east` means the box crosses the antimeridian.
public struct CoordinateBox: Equatable, Sendable {

    // MARK: Static Properties

    private static let metersPerDegreeLatitude = 111_320.0

    // MARK: Computed Properties

    public var crossesAntimeridian: Bool {
        west > east
    }

    // MARK: Properties

    public var south: Double
    public var west: Double
    public var north: Double
    public var east: Double

    // MARK: Lifecycle

    public init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south
        self.west = west
        self.north = north
        self.east = east
    }

    /// `radiusMeters` either side of `center`, wrapped past ±180°; all longitudes when that's wider than the world.
    public init(around center: CLLocationCoordinate2D, radiusMeters: Double) {
        let reach = radiusMeters / Self.metersPerDegreeLatitude
        // INVARIANT: Clamped so a box near a pole stays finite.
        let eastReach = reach / max(cos(center.latitude * .pi / 180), 0.1)
        let south = max(center.latitude - reach, -90)
        let north = min(center.latitude + reach, 90)
        guard eastReach < 180 else {
            self.init(south: south, west: -180, north: north, east: 180)
            return
        }
        self.init(
            south: south,
            west: Self.wrapped(center.longitude - eastReach),
            north: north,
            east: Self.wrapped(center.longitude + eastReach),
        )
    }

    // MARK: Static Functions

    private static func wrapped(_ longitude: Double) -> Double {
        if longitude < -180 {
            return longitude + 360
        }
        if longitude > 180 {
            return longitude - 360
        }
        return longitude
    }

    // MARK: Functions

    public func contains(latitude: Double, longitude: Double) -> Bool {
        guard (south...north).contains(latitude) else {
            return false
        }
        return crossesAntimeridian ? longitude >= west || longitude <= east : (west...east).contains(longitude)
    }
}
