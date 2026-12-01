import Foundation
import SpotModelKit

/// The last eight weeks, oldest first and this week last, as the server counted them (`ContributorStats.weeks`).
/// A week past what's stored (the app was offline since) counts when this device sent or checked something in it,
/// else it's open while it's this week and missed before. Nil until a server that sends its weeks has answered.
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

    // MARK: Properties

    let weeks: [Week]

    // MARK: Lifecycle

    /// `activity` is when each send and check was made; weeks run Monday to Sunday in `calendar`'s time zone.
    init?(stats: ContributorStats, activity: [Date], now: Date, calendar: Calendar) {
        guard !stats.weeks.isEmpty else {
            return nil
        }
        let day = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        let stored = Dictionary(stats.weeks.map { ($0.start, $0.state) }, uniquingKeysWith: { _, last in last })
        let thisWeek = Self.weekStart(of: now, in: calendar)
        let active = Set(activity.map { Self.weekStart(of: $0, in: calendar) })
        weeks = (0..<Self.shown).reversed().map { ago in
            let start = calendar.date(byAdding: .weekOfYear, value: -ago, to: thisWeek) ?? thisWeek
            let unsettled: Week = active.contains(start) ? .counted : ago == 0 ? .open : .missed
            switch stored[start.formatted(day)] {
            case .counted: return .counted
            case .rest: return .rested
            case .missed: return .missed
            case .open, nil: return unsettled
            }
        }
    }

    // MARK: Static Functions

    private static func weekStart(of date: Date, in calendar: Calendar) -> Date {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    }
}
