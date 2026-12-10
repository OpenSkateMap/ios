import CustomDump
import Foundation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
@testable import LibraryMatchKit

// MARK: - LibraryMatchSessionTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
final class LibraryMatchSessionTests {

    // MARK: Properties

    private let photos = FakePhotoLibrary()
    private let database: any DatabaseWriter
    private let engine: LibraryMatchEngine
    private let suiteName = UUID().uuidString
    private let defaults: UserDefaults
    private let session: LibraryMatchSession

    // MARK: Lifecycle

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches])
        engine = LibraryMatchEngine(
            database: database,
            library: photos.library,
            classifier: photos.classifier,
            now: { LibraryMatcherTests.now },
            calendar: LibraryMatcherTests.london,
        )
        session = LibraryMatchSession(engine: engine, library: photos.library, defaults: defaults) { "skater" }
        try database.write { db in
            let spot = LibraryMatcherTests.undercroft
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
        photos.add(LibraryMatcherTests.asset("trick", takenAt: LibraryMatcherTests.now.addingTimeInterval(-86400)))
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: Functions

    @Test
    func `before access was asked for, a refresh shows the card and never asks`() async {
        expectNoDifference(session.phase, .unknown)

        await session.refresh()

        expectNoDifference(session.phase, .notAsked)
        expectNoDifference(photos.prompts, 0)
        expectNoDifference(photos.reads, [])
    }

    @Test
    func `Find My Shots asks, scans and ends ready`() async {
        await session.findMyShots()

        expectNoDifference(session.phase, .ready)
        expectNoDifference(photos.prompts, 1)
        expectNoDifference(photos.reads, ["all"])
    }

    @Test
    func `denied access says so and scans nothing`() async {
        photos.answerPrompt(with: .denied)

        await session.findMyShots()

        expectNoDifference(session.phase, .denied)
        expectNoDifference(photos.reads, [])
    }

    @Test
    func `limited access scans what was shared and ends limited`() async {
        photos.answerPrompt(with: .limited)

        await session.findMyShots()

        expectNoDifference(session.phase, .limited)
        expectNoDifference(photos.reads, ["all"])
    }

    @Test
    func `the phase shows the scan while it runs`() async {
        photos.setAccess(.full)
        photos.holdNextRead()
        async let scanned: Void = session.refresh()
        for await _ in photos.readHeld {
            break
        }

        expectNoDifference(session.phase, .scanning(progress: 0))
        photos.releaseReads()
        await scanned

        expectNoDifference(session.phase, .ready)
        expectNoDifference(photos.reads, ["all"])
    }

    @Test
    func `access changing under a scan replaces it`() async {
        photos.setAccess(.limited)
        photos.holdNextRead()
        async let first: Void = session.refresh()
        for await _ in photos.readHeld {
            break
        }

        photos.setAccess(.full)
        await session.refresh()
        await first

        expectNoDifference(session.phase, .ready)
        expectNoDifference(photos.reads, ["all"])
    }

    @Test
    func `a scan the account's end cancels leaves the phase to the next refresh`() async throws {
        photos.setAccess(.full)
        photos.holdNextRead()
        async let scanned: Void = session.refresh()
        for await _ in photos.readHeld {
            break
        }

        try await engine.reset()
        await scanned

        expectNoDifference(session.phase, .unknown)
        await session.refresh()
        expectNoDifference(session.phase, .ready)
    }

    @Test
    func `access taken away stops showing the scan`() async {
        photos.setAccess(.full)
        await session.refresh()

        photos.setAccess(.denied)
        await session.refresh()

        expectNoDifference(session.phase, .denied)
    }

    @Test
    func `turned off, the matches go and nothing is scanned, on this launch or the next`() async throws {
        photos.setAccess(.full)
        await session.refresh()
        expectNoDifference(try matchCount(), 1)

        await session.setEnabled(false)
        await session.refresh()

        expectNoDifference(session.phase, .off)
        expectNoDifference(try matchCount(), 0)
        expectNoDifference(photos.reads, ["all"])
        let relaunched = LibraryMatchSession(engine: engine, library: photos.library, defaults: defaults) { "skater" }
        await relaunched.refresh()
        expectNoDifference(relaunched.isEnabled, false)
        expectNoDifference(relaunched.phase, .off)
        expectNoDifference(photos.reads, ["all"])
    }

    @Test
    func `turned off mid-scan, the scan stops`() async throws {
        photos.setAccess(.full)
        photos.holdNextRead()
        async let scanned: Void = session.refresh()
        for await _ in photos.readHeld {
            break
        }

        await session.setEnabled(false)
        await scanned

        expectNoDifference(session.phase, .off)
        expectNoDifference(try matchCount(), 0)
    }

    @Test
    func `turned back on, it scans again when access allows`() async throws {
        photos.setAccess(.full)
        await session.setEnabled(false)

        await session.setEnabled(true)

        expectNoDifference(session.phase, .ready)
        expectNoDifference(try matchCount(), 1)
    }

    @Test
    func `off, on and off again while the matches clear ends off, on this launch and the next`() async {
        photos.setAccess(.full)
        photos.holdNextRead(ignoringCancellation: true)
        async let scanned: Void = session.refresh()
        for await _ in photos.readHeld {
            break
        }

        // SAFETY: Each tap runs up to its wait for the clearing, which waits for the held read.
        let off = Task.immediate { await self.session.setEnabled(false) }
        let on = Task.immediate { await self.session.setEnabled(true) }
        let offAgain = Task.immediate { await self.session.setEnabled(false) }
        photos.releaseReads()
        await off.value
        await on.value
        await offAgain.value
        await scanned

        expectNoDifference(session.phase, .off)
        let relaunched = LibraryMatchSession(engine: engine, library: photos.library, defaults: defaults) { "skater" }
        expectNoDifference(relaunched.isEnabled, false)
    }

    @Test
    func `before Contribute was visited, resolving access shows Find My Shots without asking or scanning`() async {
        await session.resolveAccess()

        expectNoDifference(session.access, .notDetermined)
        expectNoDifference(session.phase, .notAsked)
        expectNoDifference(photos.prompts, 0)
        expectNoDifference(photos.reads, [])
    }

    @Test
    func `access given elsewhere resolves without a scan`() async {
        photos.setAccess(.full)

        await session.resolveAccess()

        expectNoDifference(session.access, .full)
        expectNoDifference(session.phase, .unknown)
        expectNoDifference(photos.reads, [])
    }

    @Test
    func `access taken away while it's on needs attention`() async {
        photos.setAccess(.denied)

        await session.refresh()

        expectNoDifference(session.lostAccess, true)
        await session.setEnabled(false)
        expectNoDifference(session.lostAccess, false)
    }

    @Test
    func `narrowed to limited access, it ends limited on what's still shared`() async throws {
        photos.setAccess(.full)
        await session.refresh()

        photos.setAccess(.limited)
        photos.share([])
        await session.refresh()

        expectNoDifference(session.phase, .limited)
        expectNoDifference(try matchCount(), 0)
    }

    @Test
    func `turned off while clearing fails, it stays off and clears at the next launch`() async throws {
        photos.setAccess(.full)
        await session.refresh()
        try await database.write { db in
            try #sql(
                """
                CREATE TRIGGER "keep" BEFORE DELETE ON "library_match"
                BEGIN SELECT RAISE(ABORT, 'kept'); END
                """
            )
            .execute(db)
        }

        await session.setEnabled(false)
        await session.setEnabled(true)

        expectNoDifference(session.isEnabled, false)
        expectNoDifference(try matchCount(), 1)
        try await database.write { db in try #sql(#"DROP TRIGGER "keep""#).execute(db) }
        let relaunched = LibraryMatchSession(engine: engine, library: photos.library, defaults: defaults) { "skater" }
        await relaunched.setEnabled(true)
        expectNoDifference(relaunched.isEnabled, true)
        expectNoDifference(
            photos.reads,
            ["all", "all"],
            "Cleared with the last scan's cursor, so the library is read whole again",
        )
    }

    private func matchCount() throws -> Int {
        try database.read { db in try LibraryMatch.fetchCount(db) }
    }
}
