import Foundation
import SpotModelKit

/// The last eight weeks, oldest first and this week last: counted, kept by a rest week, still open, or nothing sent.
/// The server answers only the run, so the weeks are worked out from what this device's history sent and checked,
/// replaying the server's rule; when that doesn't add up to the server's run (a video, a curator's decisions or an
/// older check aren't in the history), the run's weeks show as counted and no week as a rest week.
nonisolated struct WeekDots: Equatable {

    // MARK: Nested Types

    enum Week: Equatable {
        case counted
        case rested
        case open
        case missed
    }

    // MARK: Static Properties

    static let shown = 8

    /// The server's rule (`RULES.streak`): four weeks in a row save a rest week, up to two.
    private static let restWeekEvery = 4
    private static let maxRestWeeks = 2

    // MARK: Properties

    let weeks: [Week]
    /// The history replays to the server's run, so rest weeks are where they show.
    let isExact: Bool

    // MARK: Lifecycle

    /// `activity` is when each send and check was made; weeks run Monday to Sunday in `calendar`'s time zone.
    init(stats: ContributorStats, activity: [Date], now: Date, calendar: Calendar) {
        let thisWeek = Self.weekStart(of: now, in: calendar)
        let weeksAgo = Set(activity.compactMap { date -> Int? in
            let ago = calendar.dateComponents([.weekOfYear], from: Self.weekStart(of: date, in: calendar), to: thisWeek)
            return ago.weekOfYear.flatMap { $0 >= 0 ? $0 : nil }
        })
        var replayed = [Int: Week]()
        var run = 0
        var inARow = 0
        var rest = 0
        for ago in stride(from: weeksAgo.max() ?? 0, to: 0, by: -1) {
            if weeksAgo.contains(ago) {
                run += 1
                inARow += 1
                if inARow.isMultiple(of: Self.restWeekEvery) {
                    rest = min(Self.maxRestWeeks, rest + 1)
                }
                replayed[ago] = .counted
            } else if rest > 0 {
                rest -= 1
                inARow = 0
                replayed[ago] = .rested
            } else {
                run = 0
                inARow = 0
                replayed[ago] = .missed
            }
        }
        if stats.thisWeekCounted {
            run += 1
        }
        let isExact = run == stats.streakWeeks
        let runStart = stats.thisWeekCounted ? 0 : 1
        let serverRun = runStart..<runStart + stats.streakWeeks
        weeks = (0..<Self.shown).reversed().map { ago in
            if ago == 0 {
                stats.thisWeekCounted ? .counted : .open
            } else if isExact {
                replayed[ago] ?? .missed
            } else {
                weeksAgo.contains(ago) || serverRun.contains(ago) ? .counted : .missed
            }
        }
        self.isExact = isExact
    }

    // MARK: Static Functions

    private static func weekStart(of date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }
}
