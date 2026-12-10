import CustomDump
import FactoryKit
import Foundation
import LibraryMatchKit
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
import UIKit
@testable import ContributeKit

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct FromYourPhotosTests {

    // MARK: Static Properties

    private static let takenAt = Date(timeIntervalSince1970: 1_773_576_000)
    private static let card = LibraryMatchCard(match: match("undercroft", day: "2026-03-15", score: 1), spotTitle: "Undercroft")

    // MARK: Static Functions

    private static func spot(_ id: String, condition: SpotCondition = .skateable, isPrivate: Bool = false) -> SpotIndex {
        SpotIndex(
            id: id,
            title: id.capitalized,
            kind: .street,
            condition: condition,
            cityID: nil,
            latitude: 51.5,
            longitude: -0.1,
            version: 1,
            isPrivate: isPrivate,
        )
    }

    private static func match(_ spotID: String,
                              day: String,
                              score: Double,
                              state: LibraryMatchState = .new,
                              account: String = "skater") -> LibraryMatch {
        LibraryMatch(
            account: account,
            assetID: "\(spotID)-\(day)",
            spotID: spotID,
            day: day,
            takenAt: takenAt,
            distanceMeters: 10,
            score: score,
            state: state,
        )
    }

    private static func submission(_ id: String, of spotID: String, status: SubmissionStatus, photoCount: Int) -> MySubmission {
        MySubmission(
            id: id,
            title: spotID,
            kind: .street,
            cityID: nil,
            latitude: 51.5,
            longitude: -0.1,
            status: status,
            rejectReason: nil,
            spotID: spotID,
            changedFields: photoCount > 0 ? [.photos] : [.description],
            coverThumbhash: nil,
            createdAt: takenAt,
            updatedAt: takenAt,
            photoCount: photoCount,
        )
    }

    // MARK: Functions

    @Test
    func `the cards are the waiting matches of standing public spots, likeliest first`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches, .contributions])
        try database.write { db in
            try SpotIndex.insert {
                [
                    Self.spot("undercroft"),
                    Self.spot("gone", condition: .demolished),
                    Self.spot("secret", isPrivate: true),
                    Self.spot("ledges"),
                ]
            }
            .execute(db)
            try LibraryMatch.insert {
                [
                    Self.match("undercroft", day: "2026-03-01", score: 1),
                    Self.match("undercroft", day: "2026-03-02", score: 2),
                    Self.match("gone", day: "2026-03-01", score: 3),
                    Self.match("secret", day: "2026-03-01", score: 3),
                    Self.match("ledges", day: "2026-03-01", score: 5, state: .skipped),
                    Self.match("ledges", day: "2026-03-02", score: 5, state: .used),
                    Self.match("unindexed", day: "2026-03-01", score: 9),
                    Self.match("undercroft", day: "2026-03-03", score: 9, account: "someone else"),
                ]
            }
            .execute(db)
        }

        let cards = try database.read { db in try LibraryMatchesRequest(account: "skater").fetch(db) }

        expectNoDifference(cards.map(\.id), ["undercroft/2026-03-02", "undercroft/2026-03-01"])
        expectNoDifference(cards.map(\.spotTitle), ["Undercroft", "Undercroft"])
    }

    @Test
    func `a spot's cards are only its own`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches, .contributions])
        try database.write { db in
            try SpotIndex.insert { [Self.spot("undercroft"), Self.spot("ledges")] }.execute(db)
            try LibraryMatch.insert {
                [
                    Self.match("undercroft", day: "2026-03-01", score: 1),
                    Self.match("ledges", day: "2026-03-01", score: 2),
                    Self.match("undercroft", day: "2026-03-02", score: 3),
                ]
            }
            .execute(db)
        }

        let cards = try database.read { db in try LibraryMatchesRequest(account: "skater", spotID: "undercroft").fetch(db) }

        expectNoDifference(cards.map(\.id), ["undercroft/2026-03-02", "undercroft/2026-03-01"])
    }

    @Test
    func `no cards for a spot the person's own photos are waiting on`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches, .contributions])
        try database.write { db in
            try SpotIndex.insert { [Self.spot("undercroft"), Self.spot("ledges"), Self.spot("bank")] }.execute(db)
            try LibraryMatch.insert {
                [
                    Self.match("undercroft", day: "2026-03-01", score: 1),
                    Self.match("ledges", day: "2026-03-01", score: 2),
                    Self.match("bank", day: "2026-03-01", score: 3),
                ]
            }
            .execute(db)
            try MySubmission.insert {
                [
                    Self.submission("photos", of: "undercroft", status: .pending, photoCount: 2),
                    Self.submission("words", of: "ledges", status: .pending, photoCount: 0),
                    Self.submission("decided", of: "bank", status: .approved, photoCount: 1),
                ]
            }
            .execute(db)
        }

        let cards = try database.read { db in try LibraryMatchesRequest(account: "skater").fetch(db) }

        expectNoDifference(cards.map(\.id), ["bank/2026-03-01", "ledges/2026-03-01"])
    }

    @Test
    func `no cards for a spot the person's unsent edit adds photos to`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches, .contributions])
        let draft = { (id: String, spotID: String) in
            SubmissionDraft(
                id: id,
                title: spotID,
                about: "",
                kind: .street,
                obstacles: [],
                condition: .skateable,
                latitude: 0,
                longitude: 0,
                note: "",
                editsSpotID: spotID,
                createdAt: Self.takenAt,
            )
        }
        try database.write { db in
            try SpotIndex.insert { [Self.spot("undercroft"), Self.spot("ledges")] }.execute(db)
            try LibraryMatch.insert {
                [
                    Self.match("undercroft", day: "2026-03-01", score: 1),
                    Self.match("ledges", day: "2026-03-01", score: 2),
                ]
            }
            .execute(db)
            try SubmissionDraft.insert { [draft("photos", "undercroft"), draft("words", "ledges")] }.execute(db)
            try DraftPhoto.insert {
                DraftPhoto(
                    id: "photo",
                    draftID: "photos",
                    position: 0,
                    fileName: "photo.jpg",
                    width: 1,
                    height: 1,
                    thumbhash: "",
                    credit: nil,
                    sourceURL: nil,
                )
            }
            .execute(db)
        }

        let cards = try database.read { db in try LibraryMatchesRequest(account: "skater").fetch(db) }

        expectNoDifference(cards.map(\.id), ["ledges/2026-03-01"])
    }

    @Test
    func `more excluded matches than the limit ahead of one that shows still leave it a card`() throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .libraryMatches, .contributions])
        try database.write { db in
            try SpotIndex.insert { [Self.spot("undercroft"), Self.spot("gone", condition: .demolished)] }.execute(db)
            try LibraryMatch.insert {
                (0..<70).map { Self.match("gone", day: "2026-01-\($0)", score: 9) }
                    + [Self.match("undercroft", day: "2026-03-01", score: 1)]
            }
            .execute(db)
        }

        let cards = try database.read { db in try LibraryMatchesRequest(account: "skater").fetch(db) }

        expectNoDifference(cards.map(\.id), ["undercroft/2026-03-01"])
    }

    @Test
    func `the section shows only once there are matches whose photos can show, with the note for shared photos`() {
        let cards = [Self.card]
        let content = FromYourPhotosModel.content(for:matches:)
        let phases: [LibraryMatchSession.Phase] = [
            .unknown,
            .off,
            .notAsked,
            .denied,
            .validating,
            .scanning(progress: 0.5),
            .ready,
            .limited,
        ]

        expectNoDifference(phases.map { content($0, []) }, Array(repeating: .hidden, count: phases.count))
        expectNoDifference(content(.unknown, cards), .hidden)
        expectNoDifference(content(.notAsked, cards), .hidden)
        expectNoDifference(content(.denied, cards), .hidden)
        expectNoDifference(content(.validating, cards), .hidden)
        expectNoDifference(content(.scanning(progress: 0.5), cards), .matches(cards, isLimited: false))
        expectNoDifference(content(.ready, cards), .matches(cards, isLimited: false))
        expectNoDifference(content(.limited, cards), .matches(cards, isLimited: true))
    }

    @Test
    func `a card asks about the month this year and the year before`() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        let thisYear = Self.takenAt.addingTimeInterval(30 * 86400)
        let nextYear = Self.takenAt.addingTimeInterval(400 * 86400)

        expectNoDifference(
            LibraryMatchCell.question(for: Self.card, now: thisYear, calendar: calendar),
            "Shot this at Undercroft in March?",
        )
        expectNoDifference(
            LibraryMatchCell.question(for: Self.card, now: nextYear, calendar: calendar),
            "Shot this at Undercroft in 2026?",
        )
    }

    @Test
    func `a tap on a card's photo shows it large, its ✕ skips it and its button adds it`() {
        Container.shared.manager.push()
        defer { Container.shared.manager.pop() }
        Container.shared.photoLibrary.register { .preview }
        let cell = LibraryMatchCell(frame: CGRect(x: 0, y: 0, width: 200, height: 280))
        cell.configure(with: Self.card)
        cell.layoutIfNeeded()
        var taps = [String]()
        cell.onPreview = { taps.append("preview \($0)") }
        cell.onSkip = { taps.append("skip \($0)") }
        cell.onAdd = { taps.append("add \($0)") }
        let control = { (x: CGFloat, y: CGFloat) in cell.hitTest(CGPoint(x: x, y: y), with: nil) as? UIControl }
        let asset = Self.card.match.assetID

        // WORKAROUND: What a finger lifting inside sends: a plain control only that, a button its primary action too.
        control(100, 100)?.sendActions(for: .touchUpInside)
        // SOURCE: Just outside the 32 pt ✕, inside its 44 pt target.
        control(196, 4)?.sendActions(for: .primaryActionTriggered)
        control(100, 250)?.sendActions(for: .primaryActionTriggered)
        cell.show(UIImage(), of: asset)
        control(100, 250)?.sendActions(for: .primaryActionTriggered)

        expectNoDifference(
            taps,
            ["preview \(asset)", "skip \(asset)", "add \(asset)"],
            "Add waits for the card's photo: it adds what's shown",
        )
    }

    @Test
    func `a card whose photo changes under it adds nothing until the new photo is on it`() {
        Container.shared.manager.push()
        defer { Container.shared.manager.pop() }
        Container.shared.photoLibrary.register { .preview }
        let cell = LibraryMatchCell(frame: CGRect(x: 0, y: 0, width: 200, height: 280))
        var moved = Self.card.match
        moved.assetID = "another-asset"
        cell.configure(with: Self.card)
        cell.show(UIImage(), of: Self.card.match.assetID)
        cell.configure(with: LibraryMatchCard(match: moved, spotTitle: Self.card.spotTitle))
        cell.show(UIImage(), of: Self.card.match.assetID)
        var added = [String]()
        cell.onAdd = { added.append($0) }

        #expect(!cell.accessibilityActivate())
        #expect(cell.shownAssetID == nil)
        #expect(cell.accessibilityCustomActions?.count == 2)
        cell.show(UIImage(), of: "another-asset")
        #expect(cell.accessibilityActivate())
        expectNoDifference(added, ["another-asset"])
    }
}
