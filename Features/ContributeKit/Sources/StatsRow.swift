import AccountKit
import Foundation
import SpotModelKit

/// What the row above Your Spots says, from the stats and the curator progress: the run once something was sent, the
/// level once something was approved, and nothing at all before either.
nonisolated struct StatsRow: Equatable {

    // MARK: Nested Types

    enum Weeks: Equatable {
        case running(weeks: Int, thisWeekCounted: Bool)
        /// No run going: a fresh start with the best run and the total, never a broken streak.
        case newWeek(best: Int, total: Int)
    }

    struct Level: Equatable {
        let number: Int
        /// 0…1 of the way to the next level.
        let progress: Double
        let toNext: Int
    }

    /// A run is alive but nothing has counted this week yet.
    var isWeekOpen: Bool {
        if case .running(_, false) = weeks {
            return true
        }
        return false
    }

    // MARK: Properties

    let weeks: Weeks?
    let level: Level?
    let restWeeks: Int
    let curatorProgress: CuratorProgress?

    // MARK: Lifecycle

    init?(stats: ContributorStats?, curatorProgress: CuratorProgress?) {
        guard let stats else {
            return nil
        }
        weeks =
            if stats.streakWeeks > 0 {
                .running(weeks: stats.streakWeeks, thisWeekCounted: stats.thisWeekCounted)
            } else if stats.totalWeeks > 0 {
                .newWeek(best: stats.bestStreakWeeks, total: stats.totalWeeks)
            } else {
                nil
            }
        let span = max(stats.nextLevelPoints - stats.levelPoints, 1)
        level = stats.points > 0
            ? Level(
                number: stats.level,
                progress: min(max(Double(stats.points - stats.levelPoints) / Double(span), 0), 1),
                toNext: max(stats.nextLevelPoints - stats.points, 0),
            )
            : nil
        restWeeks = stats.restWeeks
        self.curatorProgress = curatorProgress
        guard weeks != nil || level != nil || curatorProgress != nil else {
            return nil
        }
    }
}
