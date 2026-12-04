public import Foundation
public import SQLiteData

@Table("spot_detail")
public struct SpotDetail: Identifiable, Equatable, Sendable {
    public let id: String
    public var about: String
    @Column(as: [String].JSONRepresentation.self)
    public var obstacles: [String]
    public var addedByID: String?
    public var addedByName: String?
    public var createdAt: Date
    public var version: Int
    public var fetchedAt: Date
    public var upvotes: Int
    public var downvotes: Int
    public var myVote: SpotVote
    /// When someone last confirmed the spot (still skateable, or was here); nil when nobody has.
    public var lastCheckedAt: Date?
    public var checksLast30Days: Int
    /// When this account last checked the spot, from any device and whatever the answer.
    public var myLastCheckedAt: Date?

    public init(id: String,
                about: String,
                obstacles: [String],
                addedByID: String?,
                addedByName: String?,
                createdAt: Date,
                version: Int,
                fetchedAt: Date,
                upvotes: Int = 0,
                downvotes: Int = 0,
                myVote: SpotVote = .none,
                lastCheckedAt: Date? = nil,
                checksLast30Days: Int = 0,
                myLastCheckedAt: Date? = nil) {
        self.id = id
        self.about = about
        self.obstacles = obstacles
        self.addedByID = addedByID
        self.addedByName = addedByName
        self.createdAt = createdAt
        self.version = version
        self.fetchedAt = fetchedAt
        self.upvotes = upvotes
        self.downvotes = downvotes
        self.myVote = myVote
        self.lastCheckedAt = lastCheckedAt
        self.checksLast30Days = checksLast30Days
        self.myLastCheckedAt = myLastCheckedAt
    }
}
