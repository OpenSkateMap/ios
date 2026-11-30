import CustomDump
import Foundation
import SpotModelKit
import Testing
@testable import ContributeKit

@Suite(.timeLimit(.minutes(1)))
struct WeekDotsTests {

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    /// A Wednesday at noon.
    private static let now = Date(timeIntervalSince1970: 1_796_212_800)

    private static func weeksAgo(_ weeks: Int...) -> [Date] {
        weeks.map { now.addingTimeInterval(-Double($0) * 7 * 24 * 60 * 60) }
    }

    private static func dots(streak: Int, thisWeek: Bool, activity: [Date]) -> WeekDots {
        WeekDots(
            stats: ContributorStats(id: "rider", streakWeeks: streak, thisWeekCounted: thisWeek),
            activity: activity,
            now: now,
            calendar: calendar,
        )
    }

    @Test
    func `a week the history skipped inside the run is the rest week four in a row saved`() {
        let dots = Self.dots(streak: 7, thisWeek: true, activity: Self.weeksAgo(7, 6, 5, 4, 2, 1, 0))

        #expect(dots.isExact)
        expectNoDifference(dots.weeks, [.counted, .counted, .counted, .counted, .rested, .counted, .counted, .counted])
    }

    @Test
    func `a broken run shows its empty weeks as nothing sent, and this week as open until something counts`() {
        let dots = Self.dots(streak: 3, thisWeek: false, activity: Self.weeksAgo(6, 3, 2, 1))

        #expect(dots.isExact)
        expectNoDifference(dots.weeks, [.missed, .counted, .missed, .missed, .counted, .counted, .counted, .open])
    }

    @Test
    func `when the history doesn't add up to the server's run, the run's weeks count and none is a rest week`() {
        let dots = Self.dots(streak: 3, thisWeek: true, activity: Self.weeksAgo(5, 1))

        #expect(!dots.isExact)
        expectNoDifference(dots.weeks, [.missed, .missed, .counted, .missed, .missed, .counted, .counted, .counted])
    }

    @Test
    func `weeks run Monday to Sunday`() {
        let sunday = Date(timeIntervalSince1970: 1_795_953_600)
        let monday = Date(timeIntervalSince1970: 1_795_996_800)
        let dots = Self.dots(streak: 2, thisWeek: true, activity: [sunday, monday])

        expectNoDifference(Array(dots.weeks.suffix(2)), [.counted, .counted])
        #expect(dots.isExact)
    }
}
