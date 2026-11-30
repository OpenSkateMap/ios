import AccountKit
import Foundation
import SpotModelKit

/// Where the account stands, from the stats and the curator progress: the level the navigation bar shows and the
/// explainer's lines. Nothing before the first send.
nonisolated struct StatsSummary: Equatable {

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

    let level: Level
    let weeks: Weeks?
    let bestRun: Int
    let restWeeks: Int
    let curatorProgress: CuratorProgress?

    // MARK: Lifecycle

    init?(stats: ContributorStats?, curatorProgress: CuratorProgress?) {
        guard let stats, stats.totalWeeks > 0 || stats.points > 0 || curatorProgress != nil else {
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
        level = Level(
            number: stats.level,
            progress: min(max(Double(stats.points - stats.levelPoints) / Double(span), 0), 1),
            toNext: max(stats.nextLevelPoints - stats.points, 0),
        )
        bestRun = stats.bestStreakWeeks
        restWeeks = stats.restWeeks
        self.curatorProgress = curatorProgress
    }
}
