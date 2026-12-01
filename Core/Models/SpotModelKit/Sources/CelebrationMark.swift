public import SQLiteData

/// What's already been announced to an account, so nothing is celebrated twice; `id` is the account's.
@Table("celebration_mark")
public struct CelebrationMark: Identifiable, Equatable, Sendable {

    // MARK: Nested Types

    /// The account's role as the server names it.
    public enum Role: String, CaseIterable, Sendable, QueryBindable {
        case user
        case editor
        case admin
    }

    // MARK: Properties

    public let id: String
    /// Submissions whose approval has been announced.
    @Column(as: [String].JSONRepresentation.self)
    public var approvedIDs: [String]
    public var level: Int
    public var streakWeeks: Int
    public var points: Int
    /// The account's role when last seen, so becoming a curator is noticed once.
    public var role: Role
    /// The city the account was last invited to curate, to name it when the role comes.
    public var invitedCityName: String?

    public init(id: String,
                approvedIDs: [String] = [],
                level: Int = 1,
                streakWeeks: Int = 0,
                points: Int = 0,
                role: Role = .user,
                invitedCityName: String? = nil) {
        self.id = id
        self.approvedIDs = approvedIDs
        self.level = level
        self.streakWeeks = streakWeeks
        self.points = points
        self.role = role
        self.invitedCityName = invitedCityName
    }
}
