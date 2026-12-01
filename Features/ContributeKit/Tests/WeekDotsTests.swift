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
    private static let week: TimeInterval = 7 * 24 * 60 * 60

    /// The Monday `ago` weeks before this one, as the server writes it.
    private static func monday(_ ago: Int) -> String {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        return thisWeek.addingTimeInterval(-Double(ago) * week)
            .formatted(Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day())
    }

    /// The server's weeks, oldest first, ending `endingAgo` weeks before this one.
    private static func stats(_ states: [ContributorWeek.State], endingAgo: Int = 0) -> ContributorStats {
        let weeks = states.enumerated().map { index, state in
            ContributorWeek(start: monday(endingAgo + states.count - 1 - index), state: state)
        }
        return ContributorStats(id: "rider", weeks: weeks)
    }

    private static func dots(_ stats: ContributorStats, activity: [Date] = [], now: Date = now) -> WeekDots? {
        WeekDots(stats: stats, activity: activity, now: now, calendar: calendar)
    }

    @Test
    func `the weeks are the server's, this week last`() {
        let dots = Self.dots(Self.stats([.counted, .counted, .counted, .counted, .rest, .counted, .missed, .open]))

        expectNoDifference(dots?.weeks, [.counted, .counted, .counted, .counted, .rested, .counted, .missed, .open])
    }

    @Test
    func `nothing shows before the server has sent its weeks`() {
        #expect(Self.dots(ContributorStats(id: "rider", streakWeeks: 3, thisWeekCounted: true)) == nil)
    }

    @Test
    func `offline into a new week, last week's open becomes missed and this week opens`() {
        let dots = Self.dots(Self.stats(
            [.counted, .counted, .counted, .counted, .counted, .counted, .counted, .open],
            endingAgo: 1,
        ))

        expectNoDifference(dots?.weeks, [.counted, .counted, .counted, .counted, .counted, .counted, .missed, .open])
    }

    @Test
    func `a week past what's stored counts when this device sent something in it`() {
        let lastWeek = Self.now.addingTimeInterval(-Self.week)
        let dots = Self.dots(
            Self.stats([.counted, .counted, .counted, .counted, .counted, .counted, .open], endingAgo: 1),
            activity: [lastWeek, Self.now],
        )

        expectNoDifference(dots?.weeks, Array(repeating: .counted, count: WeekDots.shown))
    }

    @Test
    func `weeks run Monday to Sunday`() {
        let sunday = Self.now.addingTimeInterval(-3 * 24 * 60 * 60)
        let dots = Self.dots(Self.stats([.open], endingAgo: 1), activity: [sunday])

        expectNoDifference(dots?.weeks.suffix(2), [.counted, .open])
    }
}
