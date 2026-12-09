public import SQLiteData

// MARK: - ContributorStats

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
    /// Every spot check the account sent, from any device; nil until a server that counts them answers.
    public var checksSent: Int?
    /// The last weeks as the server counted them, oldest first and the week it answered in last; empty until a
    /// server that sends them answers.
    @Column(as: [ContributorWeek].JSONRepresentation.self)
    public var weeks: [ContributorWeek]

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
                typicalReviewHours: Int? = nil,
                checksSent: Int? = nil,
                weeks: [ContributorWeek] = []) {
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
        self.checksSent = checksSent
        self.weeks = weeks
    }
}

// MARK: - ContributorWeek

/// One week of the run as the server counts it.
public struct ContributorWeek: Codable, Equatable, Sendable {

    // MARK: Nested Types

    public enum State: String, Codable, Sendable {
        case counted
        /// Missed, but a banked rest week kept the run.
        case rest
        case missed
        /// The week the server answered in, with nothing counted yet.
        case open
    }

    // MARK: Properties

    /// The week's Monday in the time zone the stats were asked for, `yyyy-MM-dd`.
    public var start: String
    public var state: State

    // MARK: Lifecycle

    public init(start: String, state: State) {
        self.start = start
        self.state = state
    }
}
