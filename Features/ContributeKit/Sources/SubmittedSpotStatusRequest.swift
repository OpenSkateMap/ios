import ContributionsKit
import Foundation
import SpotModelKit
import SQLiteData

// MARK: - SubmittedSpotStatus

/// Where something just sent stands, from its outbox entry while there is one, then from its history row: uploading
/// isn't sent, and only a submission the server confirmed is with the curators.
enum SubmittedSpotStatus: Equatable, Sendable {
    /// Uploading, or uploaded with no history row yet.
    case sending
    case waitingForNetwork
    case failed(reason: String)
    /// `spotID` is the spot it's for: the one edited, or a new one once it's published.
    case pending(spotID: String?)
    case approved(spotID: String?)
    case rejected(reason: String?, spotID: String?)

    // MARK: Computed Properties

    var spotID: String? {
        switch self {
        case .sending, .waitingForNetwork, .failed: nil
        case .pending(let spotID), .approved(let spotID), .rejected(_, let spotID): spotID
        }
    }

    /// On its way or past it: not waiting for the network and not refused by the outbox.
    var isOnItsWay: Bool {
        switch self {
        case .sending, .pending, .approved, .rejected: true
        case .waitingForNetwork, .failed: false
        }
    }

    /// Before a decision: what it will earn is still ahead.
    var isUndecided: Bool {
        switch self {
        case .sending, .pending: true
        case .waitingForNetwork, .failed, .approved, .rejected: false
        }
    }

    var timelineStage: ReviewTimelineView.Stage? {
        switch self {
        case .sending: .sending
        case .pending: .withReviewers
        case .approved: .approved
        case .rejected(let reason, _): .rejected(reason: reason)
        case .waitingForNetwork, .failed: nil
        }
    }
}

// MARK: - SubmittedSpotStatusRequest

struct SubmittedSpotStatusRequest: FetchKeyRequest {
    let id: String

    func fetch(_ db: Database) throws -> SubmittedSpotStatus {
        if let draft = try SubmissionDraft.find(id).fetchOne(db) {
            return SubmittedSpotStatus(draft)
        }
        guard let submission = try MySubmission.find(id).fetchOne(db) else {
            return .sending
        }
        return switch submission.status {
        case .pending: .pending(spotID: submission.spotID)
        case .approved: .approved(spotID: submission.spotID)
        case .rejected:
            .rejected(reason: submission.rejectReason.map(YourSpotsRequest.rejectReasonTitle), spotID: submission.spotID)
        }
    }
}

extension SubmittedSpotStatus {
    nonisolated init(_ draft: SubmissionDraft) {
        switch draft.status {
        case .failed: self = .failed(reason: draft.problem?.message ?? ContributeKitStrings.SpotSubmitted.Failed.defaultReason)
        case .uploading: self = .sending
        case .pending: self = draft.attempts > 0 ? .waitingForNetwork : .sending
        }
    }
}
