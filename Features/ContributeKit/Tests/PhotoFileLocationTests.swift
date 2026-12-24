import CoreLocation
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import ContributeKit

struct PhotoFileLocationTests {
    private static func jpeg(gps: [CFString: Any]?) throws -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 3)).image { _ in }
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let properties = gps.map { [kCGImagePropertyGPSDictionary: $0] as CFDictionary }
        try CGImageDestinationAddImage(destination, #require(image.cgImage), properties)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test
    func `a file's place is read with its hemispheres`() async throws {
        let rio = try Self.jpeg(gps: [
            kCGImagePropertyGPSLatitude: 22.9,
            kCGImagePropertyGPSLatitudeRef: "S",
            kCGImagePropertyGPSLongitude: 43.2,
            kCGImagePropertyGPSLongitudeRef: "W",
        ])
        let place = try #require(await PhotoFileLocation.read(from: rio))
        #expect(abs(place.latitude + 22.9) < 0.001)
        #expect(abs(place.longitude + 43.2) < 0.001)
    }

    @Test
    func `a file without a place, or that isn't an image, has none`() async throws {
        #expect(try await PhotoFileLocation.read(from: Self.jpeg(gps: nil)) == nil)
        #expect(await PhotoFileLocation.read(from: Data([1, 2, 3])) == nil)
    }

    @Test
    func `an empty, impossible or very rough fix isn't offered`() {
        let fixes: [[CFString: Any]] = [
            [kCGImagePropertyGPSLatitude: 0.0, kCGImagePropertyGPSLongitude: 0.0],
            [kCGImagePropertyGPSLatitude: 95.0, kCGImagePropertyGPSLongitude: 2.0],
            [
                kCGImagePropertyGPSLatitude: 41.4,
                kCGImagePropertyGPSLongitude: 2.2,
                kCGImagePropertyGPSHPositioningError: 900.0,
            ],
        ]
        for gps in fixes {
            #expect(PhotoFileLocation.coordinate(from: gps) == nil)
        }
    }
}
