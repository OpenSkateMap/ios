import CoreLocation
import Foundation
import SpotModelKit

// MARK: - LibraryMatcher

/// Which photos were taken at a spot, how likely each is a shot of it, and the best one per spot and day.
nonisolated enum LibraryMatcher {

    // MARK: Types

    struct Candidate: Equatable, Sendable {
        let asset: LibraryAsset
        let spot: SpotPoint
        let distanceMeters: Double
        let day: String
    }

    struct Scored: Equatable, Sendable {
        let candidate: Candidate
        let score: Double
    }

    /// Spots sorted by latitude: a photo is measured only against the thin band of them within reach.
    struct Locator {
        private let spots: [SpotPoint]

        init(_ spots: [SpotPoint]) {
            self.spots = spots.sorted { $0.latitude < $1.latitude }
        }

        func nearest(to asset: LibraryAsset) -> (spot: SpotPoint, meters: Double)? {
            let band = LibraryMatcher.radiusMeters / LibraryMatcher.metersPerDegreeLatitude
            var index = firstIndex(atOrAbove: asset.latitude - band)
            let here = CLLocation(latitude: asset.latitude, longitude: asset.longitude)
            var nearest: (spot: SpotPoint, meters: Double)?
            while index < spots.count, spots[index].latitude <= asset.latitude + band {
                let spot = spots[index]
                let meters = here.distance(from: CLLocation(latitude: spot.latitude, longitude: spot.longitude))
                if meters <= LibraryMatcher.radiusMeters, meters < nearest?.meters ?? .infinity {
                    nearest = (spot, meters)
                }
                index += 1
            }
            return nearest
        }

        private func firstIndex(atOrAbove latitude: Double) -> Int {
            var low = 0
            var high = spots.count
            while low < high {
                let middle = (low + high) / 2
                if spots[middle].latitude < latitude {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }
    }

    // MARK: Static Properties

    static let radiusMeters = 50.0
    /// The farthest a library photo's feature print is from a spot photo of the same shot. Measured on 41 photos
    /// on the map, each printed as the 512 px library thumbnail. Against its 1080 px card variant, simulated without
    /// production access (the app's 2048 px upload, resized and re-encoded as the CDN does): at most 0.07 as AVIF, 0.14 as
    /// harsh JPEG. Against 23 real second exports of the same shot through another pipeline: at most 0.24. Different shots
    /// came to at least 0.29 on other days and 0.36 at other spots, but one same-day pair of 86 came to 0.23: a frame that
    /// close to the one on the spot is dropped with it, which costs a card, never a duplicate.
    static let sameShot = 0.25
    /// A burst, or frames of one try: at the same spot this close in time to a photo already on it, a library photo is a
    /// near-duplicate of that photo however different its feature print (30 of the 42 measured frame pairs within 10 s
    /// printed further apart than `sameShot`). A different trick a minute later is a different photo, worth offering.
    static let sameMoment: TimeInterval = 10

    /// Below the shortest a degree of latitude gets (110.57 km at the equator), so the band never falls short.
    static let metersPerDegreeLatitude = 110_000.0

    private static let skateLabels: [String: Double] = ["skateboarding": 1, "skateboard": 0.8]
    /// A skatepark is the spot itself only where the spot is a park.
    private static let parkLabel = "skatepark"
    /// What an empty street spot looks like.
    private static let streetLabels: Set = [
        "stairs",
        "street",
        "sidewalk",
        "structure",
        "bench",
        "graffiti",
        "parking_lot",
        "road",
        "building",
        "bridge",
        "cityscape",
    ]
    /// A selfie or portrait rather than the spot: a skater in a full shot has a face of under 1% (measured on the test
    /// photos), a selfie's covers 10–30%.
    private static let portraitFace = 0.08
    /// Clear signs a photo isn't of the spot: food, rooms, documents. People alone aren't one: a skater mid-air with the
    /// board out of frame is labelled only `people` and `adult`.
    private static let nonMatchLabels: Set = [
        "food",
        "dessert",
        "drink",
        "cake",
        "plate",
        "interior_room",
        "kitchen",
        "bedroom",
        "living_room",
        "bathroom",
        "dining_room",
        "restaurant",
        "nightclub",
        "classroom",
        "document",
        "receipt",
        "screenshot",
    ]

    // MARK: Static Functions

    static func candidates(among assets: [LibraryAsset], near locator: Locator, calendar: Calendar) -> [Candidate] {
        assets.compactMap { asset in
            locator.nearest(to: asset).map { found in
                Candidate(asset: asset, spot: found.spot, distanceMeters: found.meters, day: day(of: asset.takenAt, in: calendar))
            }
        }
    }

    /// Nil for a clear non-match: food, a room, a document or a selfie, with nothing of a skater or a street spot. A skater
    /// in frame ranks first, an empty spot's architecture next; newer and closer break ties. The weights are first guesses,
    /// to tune against real libraries.
    static func score(_ analysis: ImageAnalysis, for candidate: Candidate, now: Date) -> Double? {
        func confidence(_ label: String) -> Double {
            Double(analysis.labels[label] ?? 0)
        }
        var skate = skateLabels.map { confidence($0.key) * $0.value }.max() ?? 0
        if candidate.spot.kind == .park {
            skate = max(skate, confidence(parkLabel) * 0.8)
        }
        let street = streetLabels.map(confidence).max() ?? 0
        let nonMatch = nonMatchLabels.map(confidence).max() ?? 0
        if nonMatch >= 0.5 || analysis.largestFace >= portraitFace, skate < 0.15, street < 0.3 {
            return nil
        }
        let ageDays = max(0, now.timeIntervalSince(candidate.asset.takenAt) / 86400)
        let recency = 1 / (1 + ageDays / 365)
        let closeness = 1 - candidate.distanceMeters / radiusMeters
        return skate + street * 0.5 + recency * 0.3 + closeness * 0.1
    }

    /// Without the photos already on their spot: the same shot, or taken within `sameMoment` of one at the same spot.
    /// `prints` are the library photos' by asset id, `spotPrints` the spots' photos' by spot id.
    static func withoutSpotPhotos(_ scored: [Scored],
                                  prints: [String: FeaturePrint],
                                  spotPrints: [String: [FeaturePrint]]) -> [Scored] {
        let onSpot = scored.filter { photo in
            guard let print = prints[photo.candidate.asset.id] else {
                return false
            }
            return spotPrints[photo.candidate.spot.id, default: []].contains { print.distance(to: $0) <= sameShot }
        }
        return scored.filter { photo in
            !onSpot.contains { shot in
                shot.candidate.spot.id == photo.candidate.spot.id
                    && abs(shot.candidate.asset.takenAt.timeIntervalSince(photo.candidate.asset.takenAt)) <= sameMoment
            }
        }
    }

    /// The keys a match was checked against, in one string that changes when they do.
    static func photosDigest(_ keys: some Sequence<String>) -> String {
        keys.sorted().joined(separator: ",")
    }

    /// One per spot and day of shooting: the best score, then the newer, then the closer. `spotPhotos` is each spot's
    /// `photosDigest`, kept with its match.
    static func best(of scored: [Scored], account: String, spotPhotos: [String: String]) -> [LibraryMatch] {
        let grouped = Dictionary(grouping: scored) { LibraryMatch.id(spotID: $0.candidate.spot.id, day: $0.candidate.day) }
        return grouped.values
            .compactMap { group in group.min(by: isBetter) }
            .sorted(by: isBetter)
            .map { best in
                LibraryMatch(
                    account: account,
                    assetID: best.candidate.asset.id,
                    spotID: best.candidate.spot.id,
                    day: best.candidate.day,
                    takenAt: best.candidate.asset.takenAt,
                    distanceMeters: best.candidate.distanceMeters,
                    score: best.score,
                    spotPhotos: spotPhotos[best.candidate.spot.id] ?? "",
                )
            }
    }

    static func day(of date: Date, in calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Every spot's fingerprint, sorted: a new or moved spot changes it.
    static func digest(of spots: [SpotPoint]) -> String {
        spots.map(fingerprint).sorted().joined(separator: " ")
    }

    /// The spots added since the scan with this digest; nil when it knew none, or one it knew has moved or gone.
    static func added(to digest: String, in spots: [SpotPoint]) -> [SpotPoint]? {
        let known = Set(digest.split(separator: " ").map(String.init))
        guard !known.isEmpty else {
            return nil
        }
        let added = spots.filter { !known.contains(fingerprint(of: $0)) }
        return spots.count - added.count == known.count ? added : nil
    }

    /// Stable across launches (FNV-1a over the id and place), unlike `Hasher`.
    private static func fingerprint(of spot: SpotPoint) -> String {
        let text = "\(spot.id)," + String(format: "%.5f,%.5f", spot.latitude, spot.longitude)
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    private static func isBetter(_ lhs: Scored, _ rhs: Scored) -> Bool {
        if lhs.score != rhs.score {
            return lhs.score > rhs.score
        }
        if lhs.candidate.asset.takenAt != rhs.candidate.asset.takenAt {
            return lhs.candidate.asset.takenAt > rhs.candidate.asset.takenAt
        }
        if lhs.candidate.distanceMeters != rhs.candidate.distanceMeters {
            return lhs.candidate.distanceMeters < rhs.candidate.distanceMeters
        }
        return lhs.candidate.asset.id < rhs.candidate.asset.id
    }
}

// MARK: - SpotPoint

/// A public spot to match photos against.
struct SpotPoint: Equatable, Sendable {
    var id: String
    var latitude: Double
    var longitude: Double
    var kind: SpotKind
}
