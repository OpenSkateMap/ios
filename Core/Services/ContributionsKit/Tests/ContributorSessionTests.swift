import CoreLocation
import CustomDump
import Foundation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
@testable import ContributionsKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ContributorSessionTests {

    private nonisolated static let now = Date(timeIntervalSince1970: 1_790_000_000)
    private nonisolated static let spot = (latitude: 51.5066, longitude: -0.1169)

    private let database: any DatabaseWriter

    init() throws {
        database = try AppDatabase.inMemory(schemas: [.spots, .contributions])
    }

    private nonisolated static func stats(points: Int, streak: Int) -> ContributorStats {
        ContributorStats(id: "rider", points: points, level: 2, levelPoints: 50, nextLevelPoints: 150, streakWeeks: streak)
    }

    private nonisolated static func fix(metresNorth: Double, accuracy: Double) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: spot.latitude + metresNorth / 111_320, longitude: spot.longitude),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: -1,
            timestamp: now,
        )
    }

    @Test
    func `the last answer shows at once, before any refresh, and a refresh asks in the device's time zone`() async throws {
        try await database.write { db in try ContributorStats.insert { Self.stats(points: 40, streak: 2) }.execute(db) }
        let (zones, zone) = AsyncStream<String>.makeStream()
        let session = session { accountID, timeZone in
            zone.yield(timeZone)
            return ContributorStats(id: accountID, points: 65, level: 2, levelPoints: 50, nextLevelPoints: 150, streakWeeks: 3)
        }

        expectNoDifference(session.stats?.points, 40)
        #expect(await session.refresh())
        let stored = try await database.read { db in try ContributorStats.find("rider").fetchOne(db) }
        expectNoDifference(stored?.points, 65)
        zone.finish()
        var asked = [String]()
        for await timeZone in zones {
            asked.append(timeZone)
        }
        expectNoDifference(asked, ["Europe/Lisbon"])
    }

    @Test
    func `a refresh that fails keeps the stored answer`() async throws {
        try await database.write { db in try ContributorStats.insert { Self.stats(points: 40, streak: 2) }.execute(db) }
        let session = session { _, _ in throw ContributionsAPIError.offline }

        #expect(await !session.refresh())
        expectNoDifference(session.stats?.points, 40)
    }

    @Test
    func `the check asks only at the spot, with a fix good to 100 m`() {
        let at = { (metres: Double, accuracy: Double) in
            ContributorSession.isAtSpot(
                Self.fix(metresNorth: metres, accuracy: accuracy),
                latitude: Self.spot.latitude,
                longitude: Self.spot.longitude,
            )
        }

        #expect(at(100, 20))
        #expect(!at(200, 20))
        #expect(!at(50, 150))
        #expect(!at(50, -1))
    }

    @Test
    func `a spot you checked asks again only after a week`() async throws {
        let session = session { accountID, _ in ContributorStats(id: accountID) }
        let fix = Self.fix(metresNorth: 20, accuracy: 10)

        #expect(await session.shouldAskForCheck("spot", latitude: Self.spot.latitude, longitude: Self.spot.longitude, fix: fix))
        _ = try await session.check("spot", answer: .skateable, at: fix)
        #expect(await !session.shouldAskForCheck("spot", latitude: Self.spot.latitude, longitude: Self.spot.longitude, fix: fix))
        try await database.write { db in
            let weekAgo = Self.now.addingTimeInterval(-8 * 24 * 60 * 60)
            try MySpotCheck.update { $0.checkedAt = #bind(weekAgo) }.execute(db)
        }
        #expect(await session.shouldAskForCheck("spot", latitude: Self.spot.latitude, longitude: Self.spot.longitude, fix: fix))
    }

    private func session(answering stats: @escaping @Sendable (String, String) async throws -> ContributorStats)
        -> ContributorSession {
        withDependencies { $0.defaultDatabase = database } operation: { makeSession(answering: stats) }
    }

    private func makeSession(answering stats: @escaping @Sendable (String, String) async throws -> ContributorStats)
        -> ContributorSession {
        ContributorSession(
            api: ContributorAPIManager(
                stats: stats,
                check: { _, answer, _ in
                    SpotCheckResult(atSpot: true, counted: true, editID: answer.goesToCurators ? "edit" : nil)
                },
                applyToCurate: { _, _ in },
            ),
            database: database,
            accountID: "rider",
            // swiftlint:disable:next force_unwrapping - a known IANA identifier always resolves
            timeZone: { TimeZone(identifier: "Europe/Lisbon")! },
            now: { Self.now },
            refreshHistory: { },
        )
    }

}
