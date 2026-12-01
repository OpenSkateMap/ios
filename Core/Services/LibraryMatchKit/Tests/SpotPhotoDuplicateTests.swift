import CustomDump
import Foundation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Synchronization
import Testing
@testable import LibraryMatchKit

// MARK: - SpotPhotoDuplicateTests

/// A photo already on its spot (uploaded from the library some other way) never becomes a card.
@Suite(.timeLimit(.minutes(1)))
struct SpotPhotoDuplicateTests {

    // MARK: Static Properties

    static let undercroft = LibraryMatcherTests.undercroft
    static let session = LibraryMatcherTests.now.addingTimeInterval(-5 * 86400)
    static let uploaded = FeaturePrint(vector: [0, 0])
    static let reencoded = FeaturePrint(vector: [0.3, 0.3])
    static let otherShot = FeaturePrint(vector: [0.6, 0])

    // MARK: Properties

    private let photos = FakePhotoLibrary(access: .full)
    private let detailsAsked = AskedSpots()
    private let database: any DatabaseWriter
    private let engine: LibraryMatchEngine

    // MARK: Lifecycle

    init() throws {
        database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches])
        let database = database
        engine = LibraryMatchEngine(
            database: database,
            library: photos.library,
            classifier: photos.classifier,
            spotImages: photos.spotImages,
            spotDetails: SpotDetailsLoader { [detailsAsked] ids in
                detailsAsked.ids.withLock { $0.append(ids) }
                try? await database.write { db in
                    try SpotDetail.upsert { Self.detail(of: "undercroft", version: 1) }.execute(db)
                    try SpotPhoto.upsert { Self.photo("photos/second.jpg", position: 1) }.execute(db)
                }
            },
            now: { LibraryMatcherTests.now },
            calendar: LibraryMatcherTests.london,
        )
        try database.write { db in
            try SpotIndex.insert {
                SpotIndex(
                    id: "undercroft",
                    title: "Undercroft",
                    kind: .street,
                    condition: .skateable,
                    cityID: nil,
                    latitude: Self.undercroft.latitude,
                    longitude: Self.undercroft.longitude,
                    version: 1,
                    coverKey: "photos/cover.jpg",
                    photoCount: 2,
                )
            }
            .execute(db)
        }
    }

    // MARK: Static Functions

    static func photo(_ key: String, position: Int) -> SpotPhoto {
        SpotPhoto(
            id: key,
            spotID: "undercroft",
            key: key,
            width: 1080,
            height: 1440,
            thumbhash: "",
            credit: nil,
            position: position,
        )
    }

    static func detail(of spotID: String, version: Int) -> SpotDetail {
        SpotDetail(
            id: spotID,
            about: "",
            obstacles: [],
            addedByID: nil,
            addedByName: nil,
            createdAt: session,
            version: version,
            fetchedAt: session,
        )
    }

    static func asset(_ id: String, minutesIn: Double) -> LibraryAsset {
        LibraryMatcherTests.asset(id, takenAt: session.addingTimeInterval(minutesIn * 60))
    }

    // MARK: Functions

    @Test
    func `a photo already on the spot and its burst are no card, and the day's next photo is`() async throws {
        photos.addSpotPhoto("photos/cover.jpg", print: Self.uploaded)
        photos.addSpotPhoto("photos/second.jpg", print: Self.otherShot)
        photos.add(Self.asset("uploaded", minutesIn: 0), labels: ["skateboarding": 1], print: Self.reencoded)
        photos.add(Self.asset("burst", minutesIn: 0.1), labels: ["skateboarding": 1], print: FeaturePrint(vector: [3, 3]))
        photos.add(Self.asset("later", minutesIn: 90), print: FeaturePrint(vector: [2, 0]))

        _ = await engine.scan(account: "skater", isLimited: false)

        expectNoDifference(try waiting().map(\.assetID), ["later"])
    }

    @Test
    func `the spot's photos come from its details, asked for when they're missing, and download once`() async throws {
        photos.addSpotPhoto("photos/cover.jpg", print: Self.uploaded)
        photos.addSpotPhoto("photos/second.jpg", print: Self.otherShot)
        photos.add(Self.asset("second", minutesIn: 0), print: FeaturePrint(vector: [0.6, 0.1]))
        photos.add(Self.asset("other", minutesIn: 120), print: FeaturePrint(vector: [5, 5]))

        _ = await engine.scan(account: "skater", isLimited: false)
        _ = await engine.scan(account: "skater", isLimited: false)

        expectNoDifference(detailsAsked.ids.withLock(\.self), [["undercroft"]])
        expectNoDifference(photos.downloads, ["photos/cover.jpg", "photos/second.jpg"])
        expectNoDifference(try waiting().map(\.assetID), ["other"])
    }

    @Test
    func `a waiting match goes once its photo is on the spot, and the day's next photo takes its place`() async throws {
        try await database.write { db in
            try SpotDetail.upsert { Self.detail(of: "undercroft", version: 1) }.execute(db)
            try SpotIndex.find("undercroft").update { $0.coverKey = #bind(nil as String?) }.execute(db)
        }
        photos.add(Self.asset("best", minutesIn: 0), labels: ["skateboarding": 1], print: Self.reencoded)
        photos.add(Self.asset("next", minutesIn: 60), print: FeaturePrint(vector: [4, 4]))
        _ = await engine.scan(account: "skater", isLimited: false)
        expectNoDifference(try waiting().map(\.assetID), ["best"])

        photos.addSpotPhoto("photos/best.jpg", print: Self.uploaded)
        try await database.write { db in
            try SpotPhoto.insert { Self.photo("photos/best.jpg", position: 0) }.execute(db)
        }
        _ = await engine.scan(account: "skater", isLimited: false)

        expectNoDifference(try waiting().map(\.assetID), ["next"])
        expectNoDifference(try waiting().map(\.spotPhotos), ["photos/best.jpg"])
    }

    @Test
    func `the photos of a spot with a waiting match are heard as they change`() async throws {
        try await database.write { db in
            try LibraryMatch.insert {
                LibraryMatch(
                    account: "skater",
                    assetID: "a",
                    spotID: "undercroft",
                    day: "2026-11-13",
                    takenAt: Self.session,
                    distanceMeters: 1,
                    score: 1,
                )
            }
            .execute(db)
        }
        var changes = engine.spotPhotoChanges(account: "skater").makeAsyncIterator()
        #expect(await changes.next() != nil)

        try await database.write { db in
            try LibraryMatch.insert {
                LibraryMatch(
                    account: "skater",
                    assetID: "b",
                    spotID: "elsewhere",
                    day: "2026-11-13",
                    takenAt: Self.session,
                    distanceMeters: 1,
                    score: 1,
                )
            }
            .execute(db)
        }
        try await database.write { db in
            try SpotPhoto.insert { Self.photo("photos/new.jpg", position: 0) }.execute(db)
        }

        #expect(await changes.next() != nil)
    }

    @Test
    func `a spot with no photos drops nothing, whatever stale details are left`() async throws {
        photos.addSpotPhoto("photos/removed.jpg", print: Self.uploaded)
        try await database.write { db in
            try SpotIndex.find("undercroft").update {
                $0.coverKey = #bind(nil as String?)
                $0.photoCount = 0
                $0.version = 2
            }
            .execute(db)
            try SpotDetail.upsert { Self.detail(of: "undercroft", version: 1) }.execute(db)
            try SpotPhoto.insert { Self.photo("photos/removed.jpg", position: 0) }.execute(db)
        }
        photos.add(Self.asset("uploaded", minutesIn: 0), labels: ["skateboarding": 1], print: Self.reencoded)

        _ = await engine.scan(account: "skater", isLimited: false)

        expectNoDifference(try waiting().map(\.assetID), ["uploaded"])
        expectNoDifference(try waiting().map(\.spotPhotos), [""])
        expectNoDifference(photos.downloads, [])
    }

    @Test
    func `nothing is dropped against a gallery that couldn't be read whole, and it's checked again`() async throws {
        let offline = LibraryMatchEngine(
            database: database,
            library: photos.library,
            classifier: photos.classifier,
            spotImages: photos.spotImages,
            now: { LibraryMatcherTests.now },
            calendar: LibraryMatcherTests.london,
        )
        photos.addSpotPhoto("photos/cover.jpg", print: Self.uploaded)
        photos.addSpotPhoto("photos/second.jpg", print: Self.otherShot)
        photos.add(Self.asset("uploaded", minutesIn: 0), labels: ["skateboarding": 1], print: Self.reencoded)

        _ = await offline.scan(account: "skater", isLimited: false)
        expectNoDifference(try waiting().map(\.spotPhotos), [LibraryMatch.unchecked])
        _ = await engine.scan(account: "skater", isLimited: false)

        expectNoDifference(try waiting().map(\.assetID), [])
    }

    private func waiting() throws -> [LibraryMatch] {
        try database.read { db in
            try LibraryMatch.where { $0.state.eq(LibraryMatchState.new) }.order(by: \.id).fetchAll(db)
        }
    }
}

// MARK: - AskedSpots

/// The spots whose details the engine asked for, call by call.
private final class AskedSpots: Sendable {
    let ids = Mutex([[String]]())
}
