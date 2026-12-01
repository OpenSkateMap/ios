import CustomDump
import Foundation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
import UIKit
@testable import ContributeKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SubmittedSpotStatusTests {

    private static let date = Date(timeIntervalSince1970: 1_790_000_000)

    private static func draft(status: OutboxStatus, attempts: Int = 0) -> SubmissionDraft {
        SubmissionDraft(
            id: "sent",
            title: "Bercy",
            about: "",
            kind: .street,
            obstacles: [],
            condition: .skateable,
            latitude: 48.8,
            longitude: 2.4,
            note: "",
            status: status,
            attempts: attempts,
            createdAt: date,
        )
    }

    private static func submission(_ status: SubmissionStatus, reason: String? = nil) -> MySubmission {
        MySubmission(
            id: "sent",
            title: "Bercy",
            kind: .street,
            cityID: nil,
            latitude: 48.8,
            longitude: 2.4,
            status: status,
            rejectReason: reason,
            spotID: status == .pending ? nil : "spot",
            changedFields: [],
            coverThumbhash: nil,
            createdAt: date,
            updatedAt: date,
        )
    }

    private static func status(draft: SubmissionDraft? = nil, submission: MySubmission? = nil) throws -> SubmittedSpotStatus {
        let database = try AppDatabase.inMemory(schemas: [.spots, .contributions])
        try database.write { db in
            try SubmissionDraft.insert { draft.map { [$0] } ?? [] }.execute(db)
            try MySubmission.insert { submission.map { [$0] } ?? [] }.execute(db)
        }
        return try database.read { db in try SubmittedSpotStatusRequest(id: "sent").fetch(db) }
    }

    @Test
    func `uploading isn't sent, and only a submission the server confirmed is with the curators`() throws {
        expectNoDifference(try Self.status(draft: Self.draft(status: .uploading)), .sending)
        expectNoDifference(try Self.status(draft: Self.draft(status: .pending, attempts: 2)), .waitingForNetwork)
        expectNoDifference(try Self.status(), .sending)
        expectNoDifference(try Self.status(submission: Self.submission(.pending)), .pending(spotID: nil))
        expectNoDifference(try Self.status(submission: Self.submission(.approved)), .approved(spotID: "spot"))
        expectNoDifference(
            try Self.status(submission: Self.submission(.rejected, reason: "wrong_location")),
            .rejected(reason: YourSpotsRequest.rejectReasonTitle("wrong_location"), spotID: "spot"),
        )
        expectNoDifference(
            [SubmittedSpotStatus.sending, .pending(spotID: nil), .approved(spotID: nil)].map(\.timelineStage),
            [.sending, .withReviewers, .approved],
        )
    }

    @Test
    func `a decision ends the timeline and stops the points it would earn`() {
        let strings = ContributeKitStrings.ReviewTimeline.self
        let sentBack = ReviewTimelineView.steps(isEdit: false, stage: .rejected(reason: "Wrong pin"), typicalWait: "A day")
        let approved = ReviewTimelineView.steps(isEdit: false, stage: .approved, typicalWait: "A day")

        expectNoDifference(sentBack.map(\.state), [.done, .done, .declined])
        expectNoDifference(sentBack.last?.detail, "Wrong pin")
        expectNoDifference(approved.map(\.state), [.done, .done, .done])
        expectNoDifference(approved.last?.title, strings.onTheMap)
        #expect(!SubmittedSpotStatus.approved(spotID: nil).isUndecided)
        #expect(!SubmittedSpotStatus.rejected(reason: nil, spotID: nil).isUndecided)
        #expect(SubmittedSpotStatus.pending(spotID: nil).isUndecided)
    }

    @Test
    func `VoiceOver hears a sent-back step by its title, never as done`() {
        let timeline = ReviewTimelineView(isEdit: false, stage: .rejected(reason: "Wrong pin"), typicalWait: nil)

        let values = timeline.accessibilityElements?.compactMap { ($0 as? UIAccessibilityElement)?.accessibilityValue }

        expectNoDifference(values, ["done", "done"])
    }
}
