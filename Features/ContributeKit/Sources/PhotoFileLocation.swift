import CoreLocation
import Foundation
import ImageIO

/// Where a photo file says it was taken, read before the intake removes its metadata.
nonisolated enum PhotoFileLocation {

    // MARK: Static Properties

    /// A fix worse than this can be streets away from the spot.
    private static let maximumErrorMeters = 200.0

    // MARK: Static Functions

    @concurrent
    static func read(from data: Data) async -> CLLocationCoordinate2D? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] else {
            return nil
        }
        return coordinate(from: gps)
    }

    static func coordinate(from gps: [CFString: Any]) -> CLLocationCoordinate2D? {
        guard let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double,
              (gps[kCGImagePropertyGPSHPositioningError] as? Double ?? 0) <= maximumErrorMeters else {
            return nil
        }
        let coordinate = CLLocationCoordinate2D(
            latitude: gps[kCGImagePropertyGPSLatitudeRef] as? String == "S" ? -latitude : latitude,
            longitude: gps[kCGImagePropertyGPSLongitudeRef] as? String == "W" ? -longitude : longitude,
        )
        // WORKAROUND: Some cameras write 0, 0 when they had no fix.
        guard CLLocationCoordinate2DIsValid(coordinate), latitude != 0 || longitude != 0 else {
            return nil
        }
        return coordinate
    }
}
