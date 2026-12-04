import CoreLocation
import CustomDump
import Foundation
import LocationKit
import SpotModelKit
import SQLiteData
import SQLiteKit
import Synchronization
import Testing
@testable import ContributionsKit

// MARK: - ContributorSessionTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ContributorSessionTests {

    private nonisolated static let spot = SpotIndex(
        id: "spot",
        title: "Ledges",
        kind: .street,
        condition: .skateable,
        cityID: nil,
        latitude: 51.5066,
        longitude: -0.1169,
        version: 1,
    )

    private let database: any DatabaseWriter
    private let time = TestTime()
    private let location = FakeLocation()

    init() throws {
        database = try AppDatabase.inMemory(schemas: [.spots, .contributions])
    }

    private nonisolated static func stats(points: Int) -> ContributorStats {
        ContributorStats(id: "rider", points: points, level: 2, levelPoints: 50, nextLevelPoints: 150, streakWeeks: 2)
    }

    @Test
    func `the last answer shows at once, before any refresh, and a refresh asks in the device's time zone`() async throws {
        try await database.write { db in try ContributorStats.insert { Self.stats(points: 40) }.execute(db) }
        let (zones, zone) = AsyncStream<String>.makeStream()
        let session = session(stats: { accountID, timeZone in
            zone.yield(timeZone)
            return ContributorStats(id: accountID, points: 65)
        })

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
        try await database.write { db in try ContributorStats.insert { Self.stats(points: 40) }.execute(db) }
        let session = session(stats: { _, _ in throw ContributionsAPIError.offline })

        #expect(await !session.refresh())
        expectNoDifference(session.stats?.points, 40)
    }

    @Test
    func `at the spot means within 150 m, with a fix good to 100 m`() {
        let at = { (metres: Double, accuracy: Double) in
            ContributorSession.isAtSpot(
                fix(metresNorth: metres, accuracy: accuracy),
                latitude: Self.spot.latitude,
                longitude: Self.spot.longitude,
            )
        }

        #expect(at(149, 20))
        #expect(!at(151, 20))
        #expect(at(50, 100))
        #expect(!at(50, 101))
        #expect(!at(50, -1))
    }

    @Test
    func `the prompt names the nearest public, standing spot the person is at, only once location is allowed`() async {
        let session = session()
        let near = SpotIndex(
            id: "near",
            title: "Near",
            kind: .plaza,
            condition: .skateable,
            cityID: nil,
            latitude: 51.5070,
            longitude: -0.1169,
            version: 1,
        )
        var hidden = Self.spot
        hidden.isPrivate = true
        var gone = Self.spot
        gone.condition = .demolished
        location.set(fix(metresNorth: 0, accuracy: 10))

        let nearest = await session.checkPrompt(among: [near, Self.spot])?.spotID
        expectNoDifference(nearest, "spot")
        let nearestPublic = await session.checkPrompt(among: [near, hidden])?.spotID
        expectNoDifference(nearestPublic, "near")
        let nearestStanding = await session.checkPrompt(among: [near, gone])?.spotID
        expectNoDifference(nearestStanding, "near")
        location.set(fix(metresNorth: 0, accuracy: 10), permission: .notAsked)
        let withoutPermission = await session.checkPrompt(among: [Self.spot])?.spotID
        expectNoDifference(withoutPermission, nil)
    }

    @Test
    func `a spot you checked asks again only after a week`() async throws {
        let session = session()
        location.set(fix(metresNorth: 20, accuracy: 10))

        let prompt = try #require(await session.checkPrompt(among: [Self.spot]))
        _ = try await session.check(prompt, answer: .skateable)
        let checkedThisWeek = await session.checkPrompt(among: [Self.spot])
        expectNoDifference(checkedThisWeek, nil)
        time.advance(by: ContributorSession.checkInterval + 1)
        location.set(fix(metresNorth: 20, accuracy: 10))

        let aWeekLater = await session.checkPrompt(among: [Self.spot])?.spotID
        expectNoDifference(aWeekLater, "spot")
    }

    @Test
    func `a check from another device, as the spot's details say, keeps it from asking for a week`() async throws {
        try await database.write { db in
            try SpotIndex.insert { Self.spot }.execute(db)
            try SpotDetail.insert {
                SpotDetail(
                    id: "spot",
                    about: "",
                    obstacles: [],
                    addedByID: nil,
                    addedByName: nil,
                    createdAt: time.now,
                    version: 1,
                    fetchedAt: time.now,
                    myLastCheckedAt: time.now,
                )
            }
            .execute(db)
        }
        let session = session()
        location.set(fix(metresNorth: 20, accuracy: 10))

        let checkedElsewhere = await session.checkPrompt(among: [Self.spot])
        expectNoDifference(checkedElsewhere, nil)
        time.advance(by: ContributorSession.checkInterval + 1)
        location.set(fix(metresNorth: 20, accuracy: 10))

        let aWeekLater = await session.checkPrompt(among: [Self.spot])?.spotID
        expectNoDifference(aWeekLater, "spot")
    }

    @Test
    func `the checks are the account's own`() async throws {
        try await database.write { db in
            try MySpotCheck.insert {
                MySpotCheck(spotID: "spot", accountID: "rider", answer: .skateable, checkedAt: time.now)
                MySpotCheck(spotID: "other", accountID: "before", answer: .visited, checkedAt: time.now)
            }
            .execute(db)
        }

        let session = session()

        expectNoDifference(session.checks.map(\.accountID), ["rider"])
    }

    @Test
    func `an answer sent long after the prompt goes without a location once the person has walked off`() async throws {
        let (checks, sent) = AsyncStream<SpotCheckLocation?>.makeStream()
        let session = session(check: { _, _, location in
            sent.yield(location)
            return SpotCheckResult(atSpot: location != nil, counted: false)
        })
        location.set(fix(metresNorth: 20, accuracy: 10))
        let prompt = try #require(await session.checkPrompt(among: [Self.spot]))

        _ = try await session.check(prompt, answer: .skateable)
        time.advance(by: ContributorSession.fixLifetime + 1)
        location.set(fix(metresNorth: 900, accuracy: 10))
        _ = try await session.check(prompt, answer: .visited)
        sent.finish()

        var locations = [SpotCheckLocation?]()
        for await location in checks {
            locations.append(location)
        }
        expectNoDifference(locations.map { $0 != nil }, [true, false])
    }

    @Test
    func `an ended account leaves nothing for the next one`() async throws {
        let ended = session()
        location.set(fix(metresNorth: 20, accuracy: 10))
        #expect(await ended.refresh())
        let prompt = try #require(await ended.checkPrompt(among: [Self.spot]))
        _ = try await ended.check(prompt, answer: .skateable)
        await ended.saveCelebrationMark(CelebrationMark(id: "rider", role: .editor))
        try await ended.applyToCurate(cityID: "london", cityName: "London", note: "")

        await ended.reset()

        let next = session(accountID: "next")
        expectNoDifference(next.stats, nil)
        expectNoDifference(next.curatorApplication, nil)
        let mark = try await next.celebrationMark()
        expectNoDifference(mark, nil)
        let nextPrompt = await next.checkPrompt(among: [Self.spot])?.spotID
        expectNoDifference(nextPrompt, "spot")
        let rows = try await database.read { db in
            try [
                ContributorStats.fetchCount(db),
                CelebrationMark.fetchCount(db),
                MySpotCheck.fetchCount(db),
                CuratorApplicationSent.fetchCount(db),
            ]
        }
        expectNoDifference(rows, [0, 0, 0, 0])
    }

    @Test
    func `an ended account's session writes nothing it's asked for afterwards`() async throws {
        let ended = session()
        location.set(fix(metresNorth: 20, accuracy: 10))
        let prompt = try #require(await ended.checkPrompt(among: [Self.spot]))

        await ended.reset()

        #expect(await !ended.refresh())
        await #expect(throws: CancellationError.self) {
            try await ended.check(prompt, answer: .skateable)
        }
        await ended.saveCelebrationMark(CelebrationMark(id: "rider", role: .editor))
        try await ended.applyToCurate(cityID: "london", cityName: "London", note: "")
        let rows = try await database.read { db in
            try [
                ContributorStats.fetchCount(db),
                CelebrationMark.fetchCount(db),
                MySpotCheck.fetchCount(db),
                CuratorApplicationSent.fetchCount(db),
            ]
        }
        expectNoDifference(rows, [0, 0, 0, 0])
    }

    @Test
    func `a check the server answers after the account ended is remembered nowhere`() async throws {
        let (arrived, arrive) = AsyncStream<Void>.makeStream()
        let (gate, open) = AsyncStream<Void>.makeStream()
        let session = session(check: { _, _, _ in
            arrive.yield()
            for await _ in gate {
                break
            }
            return SpotCheckResult(atSpot: true, counted: true)
        })
        location.set(fix(metresNorth: 20, accuracy: 10))
        let prompt = try #require(await session.checkPrompt(among: [Self.spot]))

        let sending = Task { try await session.check(prompt, answer: .skateable) }
        for await _ in arrived {
            break
        }
        await session.reset()
        open.yield()
        _ = try await sending.value

        let checks = try await database.read { db in try MySpotCheck.fetchCount(db) }
        expectNoDifference(checks, 0)
    }

    @Test
    func `stats asked for before a check landed are asked for again after it`() async throws {
        let (asked, ask) = AsyncStream<Int>.makeStream()
        let (gate, open) = AsyncStream<Void>.makeStream()
        let calls = Mutex(0)
        let session = session(stats: { accountID, _ in
            let call = calls.withLock { count in
                count += 1
                return count
            }
            ask.yield(call)
            if call == 1 {
                for await _ in gate {
                    break
                }
            }
            return ContributorStats(id: accountID, points: call * 10)
        })
        location.set(fix(metresNorth: 20, accuracy: 10))
        let prompt = try #require(await session.checkPrompt(among: [Self.spot]))
        var askedCalls = asked.makeAsyncIterator()

        let refreshing = Task { await session.refresh() }
        let firstCall = await askedCalls.next()
        expectNoDifference(firstCall, 1)
        _ = try await session.check(prompt, answer: .skateable)
        open.yield()

        let secondCall = await askedCalls.next()
        expectNoDifference(secondCall, 2)
        #expect(await refreshing.value)
        let stored = try await database.read { db in try ContributorStats.find("rider").fetchOne(db)?.points }
        expectNoDifference(stored, 20)
    }

    private func fix(metresNorth: Double, accuracy: Double) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(
                latitude: Self.spot.latitude + metresNorth / 111_320,
                longitude: Self.spot.longitude,
            ),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: -1,
            timestamp: time.now,
        )
    }

    private func session(accountID: String = "rider",
                         stats: @escaping @Sendable (String, String) async throws -> ContributorStats = { id, _ in
                             ContributorStats(id: id)
                         },
                         check: @escaping @Sendable (String, SpotCheckAnswer, SpotCheckLocation?) async throws
                             -> SpotCheckResult = { _, _, _ in SpotCheckResult(atSpot: true, counted: true) })
        -> ContributorSession {
        withDependencies { $0.defaultDatabase = database } operation: {
            ContributorSession(
                api: ContributorAPIManager(stats: stats, check: check, applyToCurate: { _, _ in }),
                database: database,
                accountID: accountID,
                location: location.manager,
                // swiftlint:disable:next force_unwrapping - a known IANA identifier always resolves
                timeZone: { TimeZone(identifier: "Europe/Lisbon")! },
                now: { [time] in time.now },
                refreshHistory: { },
            )
        }
    }
}

// MARK: - FakeLocation

private final class FakeLocation: Sendable {

    // MARK: Computed Properties

    var manager: LocationManager {
        LocationManager {
            self.state.withLock { $0.permission }
        } currentFix: {
            guard let fix = self.state.withLock({ $0.fix }) else {
                throw LocationError.unavailable
            }
            return fix
        } lastLocation: {
            self.state.withLock { $0.fix?.coordinate }
        }
    }

    // MARK: Properties

    private let state = Mutex<(permission: LocationPermission, fix: CLLocation?)>((.allowed, nil))

    // MARK: Functions

    func set(_ fix: CLLocation, permission: LocationPermission = .allowed) {
        state.withLock { $0 = (permission, fix) }
    }
}
