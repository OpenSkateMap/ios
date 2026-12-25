import SpotModelKit
import Testing
@testable import SpotsMapKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct GonePinsTests {
    private static let box = CoordinateBox(south: 0, west: 0, north: 1, east: 1)

    private static func spots(_ ids: Range<Int>, latitude: Double = 0.5) -> [SpotIndex] {
        ids.map { SpotIndex(
            id: "s\($0)",
            title: "Spot",
            kind: .street,
            condition: .skateable,
            cityID: nil,
            latitude: latitude,
            longitude: 0.5,
            version: $0,
        ) }
    }

    private static func gone(_ shown: [SpotIndex], now spots: [SpotIndex]) -> Set<String> {
        let pins = Dictionary(uniqueKeysWithValues: shown.map { ($0.id, SpotAnnotation($0)) })
        return Set(SpotsMapViewController.gone(pins, in: box, now: spots, matching: SpotFilter()).map(\.id))
    }

    @Test
    func `a pin the full page left out stays, and one a whole answer lacks goes`() {
        let limit = SpotIndex.viewportLimit

        #expect(Self.gone(Self.spots(0..<10), now: Self.spots(10..<10 + limit)).isEmpty)
        #expect(Self.gone(Self.spots(0..<2), now: Self.spots(1..<2)) == ["s0"])
    }

    @Test
    func `pins outside the box go only once there are too many`() {
        let away = Self.spots(0..<10, latitude: 5)

        #expect(Self.gone(away, now: []).isEmpty)
        #expect(Self.gone(away + Self.spots(10..<1600), now: Self.spots(10..<1600)) == Set(away.map(\.id)))
    }
}
