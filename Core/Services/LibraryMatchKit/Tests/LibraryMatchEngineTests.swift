import CustomDump
import Foundation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Synchronization
import Testing
@testable import LibraryMatchKit

// MARK: - LibraryMatchEngineTests

@Suite(.timeLimit(.minutes(1)))
struct LibraryMatchEngineTests {

    // MARK: Nested Types

    struct Row: Equatable {
        let id: String
        let assetID: String
        let state: LibraryMatchState
    }

    // MARK: Static Properties

    static let undercroft = LibraryMatcherTests.undercroft
    static let park = LibraryMatcherTests.park
    static let day = LibraryMatcherTests.now.addingTimeInterval(-5 * 86400)
    static let account = "skater"

    // MARK: Properties

    private let photos = FakePhotoLibrary(access: .full)
    private let database: any DatabaseWriter
    private let engine: LibraryMatchEngine

    // MARK: Lifecycle

    init() throws {
        database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches])
        engine = LibraryMatchEngine(
            database: database,
            library: photos.library,
            classifier: photos.classifier,
            now: { LibraryMatcherTests.now },
            calendar: LibraryMatcherTests.london,
        )
        try addSpot(Self.undercroft)
        try addSpot(Self.park)
    }

    // MARK: Functions

    @Test
    func `a scan keeps the best photo of each spot per day`() async throws {
        photos.add(LibraryMatcherTests.asset("plain", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("trick", takenAt: Self.day.addingTimeInterval(300)), labels: ["skateboarding": 0.9])
        photos.add(LibraryMatcherTests.asset("later", takenAt: Self.day.addingTimeInterval(2 * 86400)))
        photos.add(LibraryMatcherTests.asset("lunch", near: Self.park, takenAt: Self.day), labels: ["food": 0.9])
        photos.add(LibraryAsset(id: "home", latitude: 48.85, longitude: 2.35, takenAt: Self.day))

        let outcome = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(outcome, .scanned)
        expectNoDifference(try rows(), [
            Row(id: "undercroft/2026-11-13", assetID: "trick", state: .new),
            Row(id: "undercroft/2026-11-15", assetID: "later", state: .new),
        ])
    }

    @Test
    func `private and demolished spots are left out`() async throws {
        try await database.write { db in
            try SpotIndex.find("undercroft").update { $0.condition = #bind(SpotCondition.demolished) }.execute(db)
            try SpotIndex.find("park").update { $0.isPrivate = true }.execute(db)
        }
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("b", near: Self.park, takenAt: Self.day))

        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows(), [])
    }

    @Test
    func `a skipped spot and day never comes back, even with a better photo`() async throws {
        photos.add(LibraryMatcherTests.asset("plain", takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)

        await engine.setState(.skipped, ofMatch: "undercroft/2026-11-13", account: Self.account)
        photos.add(LibraryMatcherTests.asset("trick", takenAt: Self.day.addingTimeInterval(60)), labels: ["skateboarding": 1])
        photos.expireTokens()
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows(), [Row(id: "undercroft/2026-11-13", assetID: "plain", state: .skipped)])
    }

    @Test
    func `photos sent with an edit leave as used, even when a scan gave their slot another photo`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("b", near: Self.park, takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)
        let use = await LibraryMatchUse(matches: engine.matches(assetIDs: ["b"], account: Self.account))
        photos.add(LibraryMatcherTests.asset("c", near: Self.park, takenAt: Self.day.addingTimeInterval(60)), labels: [
            "skateboarding": 1
        ])
        _ = await engine.scan(account: Self.account, isLimited: false)

        try await database.write { db in try use.write(db) }
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows(), [
            Row(id: "park/2026-11-13", assetID: "b", state: .used),
            Row(id: "undercroft/2026-11-13", assetID: "a", state: .new),
        ])
    }

    @Test
    func `another account's decisions and cursor are never read, and its rows go with the next scan`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        _ = await engine.scan(account: "first", isLimited: false)
        await engine.setState(.skipped, ofMatch: "undercroft/2026-11-13", account: "first")

        let mine = await engine.matches(assetIDs: ["a"], account: Self.account)
        await engine.setState(.used, ofMatch: "undercroft/2026-11-13", account: Self.account)
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(mine, [])
        expectNoDifference(photos.reads, ["all", "all"])
        expectNoDifference(try rows(), [Row(id: "undercroft/2026-11-13", assetID: "a", state: .new)])
        let accounts = try await database.read { db in try LibraryMatch.select(\.account).fetchAll(db) }
        expectNoDifference(accounts, [Self.account])
    }

    @Test
    func `the next scan reads only what changed since, and a deleted photo's match goes`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("b", near: Self.park, takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)

        photos.add(LibraryMatcherTests.asset("c", takenAt: Self.day.addingTimeInterval(86400)))
        photos.delete("b")
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(photos.reads, ["all", "since 2"])
        expectNoDifference(try rows().map(\.assetID), ["a", "c"])
    }

    @Test
    func `a better photo of the same spot and day replaces a waiting match`() async throws {
        photos.add(LibraryMatcherTests.asset("plain", takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)

        photos.add(LibraryMatcherTests.asset("trick", takenAt: Self.day.addingTimeInterval(60)), labels: ["skateboarding": 1])
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows(), [Row(id: "undercroft/2026-11-13", assetID: "trick", state: .new)])
    }

    @Test
    func `access that changed, or a spot that moved, looks at the whole library again`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: true)
        _ = await engine.scan(account: Self.account, isLimited: false)

        try await database.write { db in try SpotIndex.find("park").update { $0.latitude = 51.6 }.execute(db) }
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(photos.reads, ["all", "all", "all"])
        expectNoDifference(photos.analyzed, ["a", "a", "a"])
    }

    @Test
    func `a new spot looks only at the photos near it, however old`() async throws {
        let ledges = SpotPoint(id: "ledges", latitude: 51.53, longitude: -0.12, kind: .street)
        for day in 0..<200 {
            photos.add(LibraryMatcherTests.asset("a\(day)", takenAt: Self.day.addingTimeInterval(Double(-day) * 86400)))
        }
        photos.add(LibraryMatcherTests.asset("old", near: ledges, takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)
        let before = photos.analyzed.count

        try addSpot(ledges)
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(Array(photos.analyzed.dropFirst(before)), ["old"])
        expectNoDifference(try rows().count, 201)
        #expect(try rows().contains(Row(id: "ledges/2026-11-13", assetID: "old", state: .new)))
    }

    @Test
    func `a photo nearer a new spot moves to it, and its old spot's day takes the runner-up`() async throws {
        let near = SpotPoint(
            id: "ledges",
            latitude: Self.undercroft.latitude + 0.0003,
            longitude: Self.undercroft.longitude,
            kind: .street,
        )
        photos.add(LibraryMatcherTests.asset("plain", takenAt: Self.day))
        photos.add(
            LibraryMatcherTests.asset("trick", near: near, takenAt: Self.day.addingTimeInterval(60)),
            labels: ["skateboarding": 1],
        )
        _ = await engine.scan(account: Self.account, isLimited: false)
        expectNoDifference(try rows().map(\.assetID), ["trick"])

        try addSpot(near)
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows(), [
            Row(id: "ledges/2026-11-13", assetID: "trick", state: .new),
            Row(id: "undercroft/2026-11-13", assetID: "plain", state: .new),
        ])
    }

    @Test
    func `a photo that moves to a new spot leaves its old one, even when its day has another name since a time zone change`()
        async throws {
        let near = SpotPoint(id: "ledges", latitude: Self.undercroft.latitude + 0.0003, longitude: -0.1169, kind: .street)
        photos.add(LibraryMatcherTests.asset("trick", near: near, takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)
        expectNoDifference(try rows().map(\.id), ["undercroft/2026-11-13"])
        var calendar = LibraryMatcherTests.london
        calendar.timeZone = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        let travelled = LibraryMatchEngine(
            database: database,
            library: photos.library,
            classifier: photos.classifier,
            now: { LibraryMatcherTests.now },
            calendar: calendar,
        )

        try addSpot(near)
        _ = await travelled.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows().map(\.id), ["ledges/2026-11-14"])
    }

    @Test
    func `reset clears the matches and the last scan`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)

        try await engine.reset()
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(photos.reads, ["all", "all"])
        expectNoDifference(try rows().map(\.assetID), ["a"])
    }

    @Test
    func `a scan the account's end interrupts writes nothing`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        photos.holdNextRead()
        async let outcome = engine.scan(account: Self.account, isLimited: false)
        for await _ in photos.readHeld {
            break
        }

        try await engine.reset()
        let ended = await outcome

        expectNoDifference(ended, .cancelled)
        expectNoDifference(try rows(), [])
        let scans = try await database.read { db in try LibraryScan.fetchCount(db) }
        expectNoDifference(scans, 0)
    }

    @Test
    func `a newer scan replaces the one under way`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        photos.holdNextRead()
        async let first = engine.scan(account: Self.account, isLimited: true)
        for await _ in photos.readHeld {
            break
        }

        let second = await engine.scan(account: Self.account, isLimited: false)
        let replaced = await first

        expectNoDifference(replaced, .cancelled)
        expectNoDifference(second, .scanned)
        expectNoDifference(try rows().map(\.assetID), ["a"])
    }

    @Test
    func `a scan started while a reset clears waits for it, then reads the library whole and writes after it`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        _ = await engine.scan(account: Self.account, isLimited: false)
        photos.add(LibraryMatcherTests.asset("b", near: Self.park, takenAt: Self.day))
        photos.holdNextRead(ignoringCancellation: true)
        async let first = engine.scan(account: Self.account, isLimited: false)
        for await _ in photos.readHeld {
            break
        }

        async let reset: Void = engine.reset()
        for await _ in photos.heldReadCancelled {
            break
        }
        let second = Task.immediate { await engine.scan(account: Self.account, isLimited: false) }
        // SAFETY: The engine takes calls in order: once this one returns, the second scan has come in.
        _ = await engine.matches(assetIDs: [], account: Self.account)
        photos.releaseReads()
        let ended = await first
        let scanned = await second.value
        try await reset

        expectNoDifference(ended, .cancelled)
        expectNoDifference(scanned, .scanned)
        expectNoDifference(photos.reads, ["all", "all"], "Not since the cursor the reset clears, which the first scan read up to")
        expectNoDifference(try rows().map(\.assetID), ["b", "a"])
    }

    @Test
    func `a deleted winner gives its day to the runner-up that didn't change`() async throws {
        photos.add(LibraryMatcherTests.asset("plain", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("trick", takenAt: Self.day.addingTimeInterval(60)), labels: ["skateboarding": 1])
        _ = await engine.scan(account: Self.account, isLimited: false)

        photos.delete("trick")
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(photos.reads, ["all", "since 2"])
        expectNoDifference(try rows(), [Row(id: "undercroft/2026-11-13", assetID: "plain", state: .new)])
    }

    @Test
    func `a winner whose location was removed goes, and the day's next photo takes its place`() async throws {
        photos.add(LibraryMatcherTests.asset("plain", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("trick", takenAt: Self.day.addingTimeInterval(60)), labels: ["skateboarding": 1])
        _ = await engine.scan(account: Self.account, isLimited: false)

        photos.removeLocation(of: "trick")
        _ = await engine.scan(account: Self.account, isLimited: false)

        expectNoDifference(try rows(), [Row(id: "undercroft/2026-11-13", assetID: "plain", state: .new)])
    }

    @Test
    func `with limited access, a match the person stopped sharing goes before the cards show`() async throws {
        photos.add(LibraryMatcherTests.asset("a", takenAt: Self.day))
        photos.add(LibraryMatcherTests.asset("b", near: Self.park, takenAt: Self.day))
        photos.share(["a", "b"])
        _ = await engine.scan(account: Self.account, isLimited: true)

        photos.share(["a"])
        let checked = Checked()
        _ = await engine.scan(account: Self.account, isLimited: true) { progress in
            if progress == 0 {
                checked.rows.withLock { $0 = try? rows().map(\.assetID) }
            }
        }

        expectNoDifference(checked.rows.withLock(\.self), ["a"])
        expectNoDifference(try rows().map(\.assetID), ["a"])
    }

    private func addSpot(_ spot: SpotPoint) throws {
        try database.write { db in
            try SpotIndex.insert {
                SpotIndex(
                    id: spot.id,
                    title: spot.id,
                    kind: spot.kind,
                    condition: .skateable,
                    cityID: nil,
                    latitude: spot.latitude,
                    longitude: spot.longitude,
                    version: 1,
                )
            }
            .execute(db)
        }
    }

    private func rows() throws -> [Row] {
        try database.read { db in
            try LibraryMatch.order(by: \.id).fetchAll(db).map { Row(id: $0.id, assetID: $0.assetID, state: $0.state) }
        }
    }
}

// MARK: - Checked

/// The rows a scan's first progress report saw.
private final class Checked: Sendable {
    let rows = Mutex<[String]?>(nil)
}
