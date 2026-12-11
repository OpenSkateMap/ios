public import SpotModelKit
public import SQLiteData

// MARK: - LibraryMatchesRequest

/// The account's waiting library matches whose spot is still public and standing, likeliest first; none for a spot the
/// person's own photos are waiting on (a suggested edit with photos, unsent or not decided yet), which may well be the
/// same shots.
/// Filtered in SQL, so the limit counts only cards that show.
public nonisolated struct LibraryMatchesRequest: FetchKeyRequest, Hashable {

    // MARK: Static Properties

    public static let limit = 20

    // MARK: Properties

    /// Nil, signed out, reads nothing.
    public let account: String?
    /// Nil reads every spot's.
    public let spotID: String?

    // MARK: Lifecycle

    public init(account: String?, spotID: String? = nil) {
        self.account = account
        self.spotID = spotID
    }

    // MARK: Functions

    public func fetch(_ db: Database) throws -> [LibraryMatchCard] {
        guard let account else {
            return []
        }
        let waitingOn = MySubmission
            .where { $0.status.eq(SubmissionStatus.pending) && $0.photoCount.gt(0) && $0.spotID.isNot(nil) }
            .select { $0.spotID ?? "" }
        let unsent = SubmissionDraft
            .join(DraftPhoto.all) { $0.id.eq($1.draftID) }
            .where { draft, _ in draft.editsSpotID.isNot(nil) }
            .select { draft, _ in draft.editsSpotID ?? "" }
        var waiting = LibraryMatch.where {
            $0.account.eq(account) && $0.state.eq(LibraryMatchState.new) && !$0.spotID.in(waitingOn)
                && !$0.spotID.in(unsent)
        }
        if let spotID {
            waiting = waiting.where { $0.spotID.eq(spotID) }
        }
        return try waiting
            .order { ($0.score.desc(), $0.takenAt.desc()) }
            .join(SpotIndex.publicStanding) { $0.spotID.eq($1.id) }
            .select { ($0, $1.title) }
            .limit(Self.limit)
            .fetchAll(db)
            .map { LibraryMatchCard(match: $0, spotTitle: $1) }
    }
}

// MARK: - LibraryMatchCard

public nonisolated struct LibraryMatchCard: Identifiable, Equatable, Sendable {

    // MARK: Computed Properties

    public var id: LibraryMatch.ID {
        match.id
    }

    // MARK: Properties

    public let match: LibraryMatch
    public let spotTitle: String

    // MARK: Lifecycle

    public init(match: LibraryMatch, spotTitle: String) {
        self.match = match
        self.spotTitle = spotTitle
    }
}
