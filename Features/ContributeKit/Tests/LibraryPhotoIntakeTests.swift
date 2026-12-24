import ContributionsKit
import CustomDump
import FactoryKit
import Foundation
import LibraryMatchKit
import Observation
import PhotoUploadKit
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
import UIKit
@testable import ContributeKit

// MARK: - LibraryPhotoIntakeTests

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct LibraryPhotoIntakeTests {

    // MARK: Static Properties

    private static let spot = SpotEditTarget(
        spotID: "undercroft",
        title: "Undercroft",
        about: "",
        kind: .street,
        obstacles: [],
        condition: .skateable,
        latitude: 51.5066,
        longitude: -0.1169,
        address: nil,
        photos: [],
    )

    // MARK: Functions

    @Test
    func `an edit opened with a library photo starts with it, and its match is used with the edit in the outbox`()
        async throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .contributions, .libraryMatches])
        let match = LibraryMatch(
            account: "skater",
            assetID: "asset-1",
            spotID: "undercroft",
            day: "2026-03-15",
            takenAt: Date(timeIntervalSince1970: 1_773_576_000),
            distanceMeters: 12,
            score: 1.2,
        )
        try await database.write { db in try LibraryMatch.insert { match }.execute(db) }
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        var library = PhotoLibrary.preview
        library.imageData = { $0 == "asset-1" ? jpeg : nil }
        let files = OutboxFiles(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let outbox = ContributionsOutbox(api: .preview, photos: .preview, database: database, files: files)
        let engine = LibraryMatchEngine(database: database, library: library, classifier: .preview)
        let defaults = try Defaults()
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.contributionsSession.register { ContributionsSession(outbox: outbox, photos: .preview) }
        container.photoLibrary.register { library }
        container.libraryMatchSession.register {
            LibraryMatchSession(engine: engine, library: library, defaults: defaults.store) { "skater" }
        }

        try await withDependencies {
            $0.defaultDatabase = database
        } operation: {
            let model = NewSpotModel(editing: Self.spot, libraryPhotoIDs: ["asset-1"])

            expectNoDifference(model.libraryPhotoTiles.count, 1)
            for await isReady in Observations({ model.form.photos.first?.added?.prepared != nil }) where isReady {
                break
            }
            try await database.write { db in
                try LibraryMatch.find(match.id).update { $0.assetID = "asset-2" }.execute(db)
            }
            for id in model.libraryPhotoTiles {
                model.edit { $0.updateAddedPhoto(id) { $0.credit.isAnswered = true } }
            }
            let submission = await model.submit()

            guard case .saved = submission else {
                Issue.record("The edit wasn't saved: \(submission)")
                return
            }
            let stored = try await database.read { db in try LibraryMatch.find(match.id).fetchOne(db) }
            expectNoDifference(stored?.state, .used)
            expectNoDifference(
                stored?.assetID,
                "asset-1",
                "A scan gave the slot another photo meanwhile: the one sent still decides it",
            )
        }
    }

    @Test
    func `Suggest an Edit suggests the spot's shots not added yet, and one added is used with the edit`() async throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .contributions, .libraryMatches])
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        var library = PhotoLibrary.preview
        library.access = { .full }
        library.imageData = { _ in jpeg }
        let files = OutboxFiles(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let outbox = ContributionsOutbox(api: .preview, photos: .preview, database: database, files: files)
        let engine = LibraryMatchEngine(database: database, library: library, classifier: .preview)
        let defaults = try Defaults()
        let session = LibraryMatchSession(engine: engine, library: library, defaults: defaults.store) { "skater" }
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.contributionsSession.register { ContributionsSession(outbox: outbox, photos: .preview) }
        container.photoLibrary.register { library }
        container.libraryMatchSession.register { session }
        let match: @Sendable (String, String) -> LibraryMatch = { asset, day in
            LibraryMatch(
                account: "skater",
                assetID: asset,
                spotID: "undercroft",
                day: day,
                takenAt: Date(timeIntervalSince1970: 1_773_576_000),
                distanceMeters: 12,
                score: 1,
            )
        }

        try await withDependencies {
            $0.defaultDatabase = database
        } operation: {
            await session.refresh()
            try await database.write { db in
                try SpotIndex.insert {
                    SpotIndex(
                        id: "undercroft",
                        title: "Undercroft",
                        kind: .street,
                        condition: .skateable,
                        cityID: nil,
                        latitude: 51.5066,
                        longitude: -0.1169,
                        version: 1,
                        isPrivate: false,
                    )
                }
                .execute(db)
                try LibraryMatch.insert { [match("asset-1", "2026-03-15"), match("asset-2", "2026-03-16")] }.execute(db)
            }
            let model = NewSpotModel(editing: Self.spot, libraryPhotoIDs: ["asset-1"])
            for await suggested in Observations({ model.suggestions.map(\.match.assetID) }) where !suggested.isEmpty {
                expectNoDifference(suggested, ["asset-2"], "The photo the edit opened with isn't suggested again")
                break
            }

            let card = try #require(model.suggestions.first)
            #expect(model.addSuggestion(card) != nil)
            #expect(model.addSuggestion(card) == nil, "A suggestion already added isn't added twice")
            expectNoDifference(model.suggestions, [])
            expectNoDifference(model.libraryPhotoTiles.count, 2)
            for await isReady in Observations({ model.form.photos.allSatisfy { $0.added?.prepared != nil } }) where isReady {
                break
            }
            for id in model.libraryPhotoTiles {
                model.edit { $0.updateAddedPhoto(id) { $0.credit.isAnswered = true } }
            }
            let submission = await model.submit()

            guard case .saved = submission else {
                Issue.record("The edit wasn't saved: \(submission)")
                return
            }
            let states = try await database.read { db in try LibraryMatch.order(by: \.day).fetchAll(db).map(\.state) }
            expectNoDifference(states, [.used, .used])
        }
    }

    @Test
    func `Find My Shots is offered on the first edit, before Contribute was ever shown`() async throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches])
        var library = PhotoLibrary.preview
        library.requestAccess = {
            Issue.record("Opening the menu asked for access")
            return .denied
        }
        let engine = LibraryMatchEngine(database: database, library: library, classifier: .preview)
        let defaults = try Defaults()
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.libraryMatchSession.register {
            LibraryMatchSession(engine: engine, library: library, defaults: defaults.store) { "skater" }
        }

        await withDependencies {
            $0.defaultDatabase = database
        } operation: {
            let model = NewSpotModel(editing: Self.spot)
            expectNoDifference(model.offersFindMyShots, false)

            await model.resolveFindMyShots()

            expectNoDifference(model.offersFindMyShots, true)
        }
    }
}

// MARK: - Defaults

/// A defaults suite of the test's own, removed with it.
private final class Defaults {

    // MARK: Properties

    let store: UserDefaults

    private let name = UUID().uuidString

    // MARK: Lifecycle

    init() throws {
        store = try #require(UserDefaults(suiteName: name))
    }

    deinit {
        store.removePersistentDomain(forName: name)
    }
}
