import Foundation
import SpotModelKit
import SQLiteData

// MARK: - LibraryMatchesRequest

/// The account's waiting library matches whose spot is still public and standing, likeliest first; none for a spot the
/// person's own photos are waiting on (a suggested edit with photos, not decided yet), which may well be the same shots.
/// Filtered in SQL, so the limit counts only cards that show.
nonisolated struct LibraryMatchesRequest: FetchKeyRequest, Hashable {
    static let limit = 20

    /// Nil, signed out, reads nothing.
    let account: String?

    func fetch(_ db: Database) throws -> [LibraryMatchCard] {
        guard let account else {
            return []
        }
        let waitingOn = MySubmission
            .where { $0.status.eq(SubmissionStatus.pending) && $0.photoCount.gt(0) && $0.spotID.isNot(nil) }
            .select { $0.spotID ?? "" }
        return try LibraryMatch
            .where { $0.account.eq(account) && $0.state.eq(LibraryMatchState.new) && !$0.spotID.in(waitingOn) }
            .order { ($0.score.desc(), $0.takenAt.desc()) }
            // Inline until SpotModelKit has one scope for public, standing spots.
            .join(SpotIndex.where { !$0.isPrivate && $0.condition.neq(SpotCondition.demolished) }) { $0.spotID.eq($1.id) }
            .select { ($0, $1.title) }
            .limit(Self.limit)
            .fetchAll(db)
            .map { LibraryMatchCard(match: $0, spotTitle: $1) }
    }
}

// MARK: - LibraryMatchCard

nonisolated struct LibraryMatchCard: Identifiable, Equatable, Sendable {
    var id: LibraryMatch.ID {
        match.id
    }

    let match: LibraryMatch
    let spotTitle: String
}
