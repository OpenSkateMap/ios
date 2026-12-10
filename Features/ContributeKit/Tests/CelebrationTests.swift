import AccountKit
import CustomDump
import SpotModelKit
import Testing
@testable import ContributeKit

// MARK: - CelebrationTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct CelebrationTests {

    private static func stats(points: Int = 30, level: Int = 1, streak: Int = 1) -> ContributorStats {
        ContributorStats(id: "rider", points: points, level: level, streakWeeks: streak, totalWeeks: streak)
    }

    private static func photos(_ id: String, of title: String, count: Int) -> Celebration.Approval {
        Celebration.Approval(id: id, title: title, isNewSpot: false, photoCount: count)
    }

    private static func spot(_ id: String, _ title: String) -> Celebration.Approval {
        Celebration.Approval(id: id, title: title, isNewSpot: true, photoCount: 1)
    }

    private static func input(_ stats: ContributorStats,
                              _ approvals: [Celebration.Approval] = [],
                              role: Account.Role = .user,
                              invited: String? = nil) -> Celebration.Input {
        Celebration.Input(stats: stats, approvals: approvals, role: role, invitedCityName: invited)
    }

    @Test
    func `the first look at an account is its baseline: what's already there is never announced`() {
        let (celebration, mark) = Celebration.evaluate(
            Self.input(Self.stats(points: 400, level: 4, streak: 9), [Self.spot("a", "Bercy")]),
            since: nil,
        )

        #expect(celebration == nil)
        expectNoDifference(mark, CelebrationMark(id: "rider", approvedIDs: ["a"], level: 4, streakWeeks: 9, points: 400))
    }

    @Test
    func `the first approval ever leads, and the same answer again announces nothing`() {
        let (_, baseline) = Celebration.evaluate(Self.input(Self.stats(points: 0)), since: nil)
        let approved = Self.input(Self.stats(points: 25), [Self.spot("a", "Bercy Ledges")])

        let (celebration, mark) = Celebration.evaluate(approved, since: baseline)
        let (again, _) = Celebration.evaluate(approved, since: mark)

        expectNoDifference(
            celebration,
            Celebration(moments: [.firstApproval(title: "Bercy Ledges")], quietApprovals: [], points: 25),
        )
        #expect(again == nil)
    }

    @Test
    func `points gained with nothing to announce are counted in the next celebration`() {
        let mark = CelebrationMark(id: "rider", approvedIDs: [], level: 1, streakWeeks: 1, points: 30)
        let (silent, carried) = Celebration.evaluate(Self.input(Self.stats(points: 40)), since: mark)
        let (celebration, _) = Celebration.evaluate(
            Self.input(Self.stats(points: 55), [Self.spot("a", "Bercy")]),
            since: carried,
        )

        #expect(silent == nil)
        expectNoDifference(celebration?.points, 25)
    }

    @Test
    func `moments that land together merge under the highest: curator, level, milestone, then a spot`() {
        let mark = CelebrationMark(
            id: "rider",
            approvedIDs: ["old"],
            level: 3,
            streakWeeks: 3,
            points: 300,
            invitedCityName: "Lisbon",
        )
        let (celebration, next) = Celebration.evaluate(
            Self.input(
                Self.stats(points: 345, level: 4, streak: 4),
                [Self.spot("new", "Bercy"), Self.photos("p", of: "République", count: 2), Self.spot("old", "Nation")],
                role: .editor,
            ),
            since: mark,
        )

        expectNoDifference(
            celebration?.moments,
            [.curator(city: "Lisbon"), .level(4), .streak(weeks: 4), .newSpot(title: "Bercy")],
        )
        expectNoDifference(celebration?.quietApprovals, [Self.photos("p", of: "République", count: 2)])
        expectNoDifference(celebration?.points, 45)
        expectNoDifference(next.approvedIDs, ["old", "new", "p"])
        expectNoDifference(next.role, .editor)
    }

    @Test
    func `photos and fixes are quiet, and eight weeks is the one milestone without confetti`() {
        let mark = CelebrationMark(id: "rider", approvedIDs: ["old"], level: 2, streakWeeks: 7, points: 100)
        let (celebration, _) = Celebration.evaluate(
            Self.input(
                Self.stats(points: 110, level: 2, streak: 8),
                [Self.photos("p", of: "Bercy", count: 2), Self.spot("old", "Nation")],
            ),
            since: mark,
        )

        expectNoDifference(celebration?.moments, [.streak(weeks: 8)])
        #expect(celebration?.moments.first?.isConfetti == false)
        expectNoDifference(celebration?.quietApprovals.map(\.id), ["p"])
    }

    @Test
    func `milestones are 4, 8, 12 and 26 weeks, then every year, the biggest one a run passed`() {
        expectNoDifference(Celebration.milestone(from: 3, to: 4), 4)
        expectNoDifference(Celebration.milestone(from: 4, to: 7), nil)
        expectNoDifference(Celebration.milestone(from: 11, to: 26), 26)
        expectNoDifference(Celebration.milestone(from: 51, to: 53), 52)
        expectNoDifference(Celebration.milestone(from: 103, to: 104), 104)
        expectNoDifference(Celebration.milestone(from: 9, to: 0), nil)
    }

    @Test
    func `a run that ended and came back to four weeks is celebrated again`() {
        let ended = CelebrationMark(id: "rider", approvedIDs: [], level: 1, streakWeeks: 0, points: 30)

        let (celebration, _) = Celebration.evaluate(Self.input(Self.stats(points: 30, streak: 4)), since: ended)

        expectNoDifference(celebration?.moments, [.streak(weeks: 4)])
    }
}

// MARK: - StatsSummaryTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct StatsSummaryTests {

    @Test
    func `nothing before the first send; the level from the first send on, empty until something's approved`() {
        #expect(StatsSummary(stats: ContributorStats(id: "rider"), curatorProgress: nil) == nil)
        let sent = StatsSummary(
            stats: ContributorStats(id: "rider", streakWeeks: 1, totalWeeks: 1, thisWeekCounted: true),
            curatorProgress: nil,
        )
        expectNoDifference(sent?.weeks, .running(weeks: 1, thisWeekCounted: true))
        expectNoDifference(sent?.level, StatsSummary.Level(number: 1, progress: 0, toNext: 50))
    }

    @Test
    func `a run that ended shows a new week with the best run and the total, never a broken streak`() {
        let summary = StatsSummary(
            stats: ContributorStats(
                id: "rider",
                points: 80,
                level: 2,
                levelPoints: 50,
                nextLevelPoints: 150,
                bestStreakWeeks: 9,
                totalWeeks: 31,
            ),
            curatorProgress: nil,
        )

        expectNoDifference(summary?.weeks, .newWeek(best: 9, total: 31))
        expectNoDifference(summary?.level, StatsSummary.Level(number: 2, progress: 0.3, toNext: 70))
        #expect(summary?.isWeekOpen == false)
    }

    @Test
    func `a live run with nothing this week yet is an open week, with the way to curating its city`() {
        let summary = StatsSummary(
            stats: ContributorStats(id: "rider", points: 60, streakWeeks: 6, totalWeeks: 6, thisWeekCounted: false, restWeeks: 1),
            curatorProgress: CuratorProgress(city: CuratorCity(cityID: "lis", cityName: "Lisbon", spotsOnMap: 7), needed: 10),
        )

        #expect(summary?.isWeekOpen == true)
        expectNoDifference(summary?.curatorProgress?.city.spotsOnMap, 7)
    }
}
