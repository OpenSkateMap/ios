import AccountKit
import ContributionsKit
import CustomDump
import FactoryKit
import Foundation
import PhotoUploadKit
import ReviewKit
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
@testable import ContributeKit

// MARK: - ContributeModelTests

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ContributeModelTests {

    // MARK: Static Properties

    private static let now = Date(timeIntervalSince1970: 1_791_633_600)
    private static let london = City(
        id: "london",
        slug: "london",
        name: "London",
        countryCode: "GB",
        minLatitude: 51.28,
        minLongitude: -0.51,
        maxLatitude: 51.69,
        maxLongitude: 0.33,
    )

    // MARK: Static Functions

    private static func submission(_ id: String,
                                   _ title: String,
                                   _ kind: SpotKind,
                                   _ status: SubmissionStatus,
                                   daysAgo: Double) -> MySubmission {
        let date = now.addingTimeInterval(-daysAgo * 86400)
        return MySubmission(
            id: id,
            title: title,
            kind: kind,
            cityID: london.id,
            latitude: 51.506,
            longitude: -0.116,
            status: status,
            rejectReason: nil,
            spotID: status == .approved ? "spot-\(id)" : nil,
            coverThumbhash: nil,
            createdAt: date,
            updatedAt: date,
        )
    }

    // MARK: Functions

    @Test
    func `published and private spots open, and a private one says where it went`() throws {
        var secret = Self.submission("p", "Back Garden Rail", .diy, .approved, daysAgo: 0)
        secret.collectionID = "night"
        let night = SpotCollection(
            id: "night",
            name: "Night Sessions",
            about: "",
            visibility: .private,
            kind: .custom,
            look: CollectionLook(color: .sky),
            role: .owner,
            ownerID: "rider",
            ownerName: "Local Rider",
            ownerUsername: "local_rider",
            memberCount: 0,
            coverKey: nil,
            coverThumbhash: nil,
            position: 0,
            createdAt: Self.now,
            updatedAt: Self.now,
        )
        try withEnvironment(submissions: [
            secret,
            Self.submission("c", "Well Ledges", .plaza, .approved, daysAgo: 1),
            Self.submission("a", "Queens Walk Ledges", .street, .pending, daysAgo: 2),
        ], collections: [night]) {
            let spots = ContributeModel().spots

            expectNoDifference(spots.map(\.spotID), ["spot-p", "spot-c", nil])
            expectNoDifference(spots.first?.badge, .private(collection: "Night Sessions"))
        }
    }

    private func withEnvironment(submissions: [MySubmission],
                                 collections: [SpotCollection],
                                 _ body: () throws -> Void) throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .contributions])
        try database.write { db in
            try City.insert { Self.london }.execute(db)
            try MySubmission.insert { submissions }.execute(db)
            try SpotCollection.insert { collections }.execute(db)
        }
        let account = Account(id: "rider", name: "Local Rider", email: "rider@example.com", role: .user, createdAt: Self.now)
        let files = OutboxFiles(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let outbox = ContributionsOutbox(api: .preview, photos: .preview, database: database, files: files)
        let queue = ReviewAPIManager(
            queue: { _, _ in ReviewQueue(cityIDs: nil, cards: []) },
            approve: ReviewAPIManager.preview.approve,
            reject: ReviewAPIManager.preview.reject,
            undo: ReviewAPIManager.preview.undo,
            approveVideo: ReviewAPIManager.preview.approveVideo,
            rejectVideo: ReviewAPIManager.preview.rejectVideo,
            undoVideo: ReviewAPIManager.preview.undoVideo,
        )

        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.database.register { database }
        container.authSession.register {
            AuthSession(
                apple: .preview,
                google: .preview,
                api: .preview,
                keychain: .preview(signedInAs: account),
                endAccountScope: { },
            )
        }
        container.contributionsSession.register { ContributionsSession(outbox: outbox, photos: .preview) }
        container.reviewSession.register { ReviewSession(api: queue) }
        try withDependencies {
            $0.defaultDatabase = database
        } operation: {
            try body()
        }
    }
}
