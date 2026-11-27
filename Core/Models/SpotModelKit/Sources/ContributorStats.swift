public import Foundation
public import SQLiteData

/// The account's points, level and weeks as the server last computed them; `id` is the account's.
@Table("contributor_stats")
public struct ContributorStats: Identifiable, Equatable, Sendable {
    public let id: String
    public var points: Int
    public var level: Int
    /// Where the current level starts.
    public var levelPoints: Int
    /// Where the next level starts; there's always one.
    public var nextLevelPoints: Int
    /// Weeks in a row with something sent, ending this week if it counts yet, else last week.
    public var streakWeeks: Int
    public var bestStreakWeeks: Int
    public var totalWeeks: Int
    public var thisWeekCounted: Bool
    public var restWeeks: Int
    /// Everyone's median from sending to a decision; nil while there are too few decisions.
    public var typicalReviewHours: Int?

    public init(id: String,
                points: Int = 0,
                level: Int = 1,
                levelPoints: Int = 0,
                nextLevelPoints: Int = 50,
                streakWeeks: Int = 0,
                bestStreakWeeks: Int = 0,
                totalWeeks: Int = 0,
                thisWeekCounted: Bool = false,
                restWeeks: Int = 0,
                typicalReviewHours: Int? = nil) {
        self.id = id
        self.points = points
        self.level = level
        self.levelPoints = levelPoints
        self.nextLevelPoints = nextLevelPoints
        self.streakWeeks = streakWeeks
        self.bestStreakWeeks = bestStreakWeeks
        self.totalWeeks = totalWeeks
        self.thisWeekCounted = thisWeekCounted
        self.restWeeks = restWeeks
        self.typicalReviewHours = typicalReviewHours
    }
}
