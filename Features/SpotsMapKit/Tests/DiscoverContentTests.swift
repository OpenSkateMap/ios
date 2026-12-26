import ComponentKit
import FactoryKit
import Foundation
import LocationKit
import MapKit
import Observation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
import UIKit
@testable import SpotsKit
@testable import SpotsMapKit

// MARK: - DiscoverContentTests

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct DiscoverContentTests {

    // MARK: Types

    enum Sync: Sendable {
        case running
        case failed
        case synced
    }

    enum Resting: Sendable {
        case place
        case country
        case collection
    }

    struct Situation: CustomTestStringConvertible {

        // MARK: Computed Properties

        var testDescription: String {
            "\(resting), spots \(spots), a city elsewhere \(city), filter hides them \(filtered), sync \(sync)"
        }

        // MARK: Properties

        var spots = false
        var city = false
        var filtered = false
        var resting = Resting.place
        var sync: Sync
        var content: DiscoverContent
    }

    // MARK: Static Properties

    nonisolated private static let situations = [
        Situation(spots: true, sync: .running, content: .list),
        Situation(spots: true, sync: .failed, content: .list),
        Situation(spots: true, sync: .synced, content: .list),
        Situation(spots: false, sync: .running, content: .loading),
        Situation(spots: false, sync: .failed, content: .failed),
        Situation(spots: false, sync: .synced, content: .list),
        Situation(spots: true, filtered: true, sync: .running, content: .loading),
        Situation(spots: true, filtered: true, sync: .failed, content: .failed),
        Situation(spots: true, filtered: true, sync: .synced, content: .noMatches),
        Situation(spots: true, resting: .country, sync: .running, content: .loading),
        Situation(spots: true, resting: .country, sync: .failed, content: .failed),
        Situation(spots: true, resting: .country, sync: .synced, content: .noCity),
        Situation(spots: false, city: true, sync: .failed, content: .list),
        Situation(spots: true, city: true, filtered: true, sync: .failed, content: .noMatches),
        Situation(spots: true, city: true, resting: .country, sync: .failed, content: .noCity),
        Situation(spots: true, resting: .collection, sync: .running, content: .list),
        Situation(spots: true, resting: .collection, sync: .failed, content: .list),
        Situation(spots: false, resting: .collection, sync: .failed, content: .emptyCollection),
        Situation(spots: false, resting: .collection, sync: .synced, content: .emptyCollection),
    ]

    private static let area = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.5, longitude: -0.12),
        span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1),
    )

    private static let country = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.5, longitude: -0.12),
        span: MKCoordinateSpan(latitudeDelta: 8, longitudeDelta: 8),
    )

    nonisolated private static let collection = SpotCollection(
        id: "c1",
        name: "Ledges",
        about: "",
        visibility: .private,
        kind: .custom,
        look: CollectionLook(color: .blue),
        role: .owner,
        ownerID: "me",
        ownerName: "Local Rider",
        ownerUsername: nil,
        memberCount: 1,
        coverKey: nil,
        coverThumbhash: nil,
        position: 0,
        createdAt: Date(timeIntervalSince1970: 1_791_590_400),
        updatedAt: Date(timeIntervalSince1970: 1_791_590_400),
    )

    // MARK: Functions

    @Test(arguments: [Sync.running, .failed])
    func `spots stored before the cities are listed without a message over them`(sync: Sync) async throws {
        UIView.followLayoutDirection()
        try await withModel(spots: true, sync: sync) { model in
            let sheet = DiscoverSheetController(model: model)
            sheet.loadViewIfNeeded()
            sheet.updateProperties()

            let list = try #require(sheet.view.descendant(UICollectionView.self))
            let message = try #require(sheet.view.descendant(UIContentUnavailableView.self))
            #expect(list.numberOfSections == 1)
            #expect(message.isHidden)
        }
    }

    @Test(arguments: situations)
    func `the list or one message, by what is stored and how the first sync went`(situation: Situation) async throws {
        try await withModel(spots: situation.spots, city: situation.city, sync: situation.sync) { model in
            if situation.filtered {
                model.setFilter(SpotFilter(kinds: [.park]))
                await wait { model.citySpots.isEmpty }
            }
            switch situation.resting {
            case .place:
                break

            case .country:
                model.regionChanged(Self.country, showing: Self.country, byUser: true)
                await wait { model.place == nil && model.citySpots.isEmpty }

            case .collection:
                model.show(CollectionFocus(id: "c1", name: "Ledges", kind: .custom, spotIDs: ["s1"]))
                await wait { model.listedCollection != nil }
            }

            #expect(model.content == situation.content)
        }
    }

    @Test(arguments: [
        (false, Sync.running, nil),
        (false, .synced, SpotsMapKitStrings.Discover.noSpots),
        (true, .running, SpotsMapKitStrings.Discover.spots(1)),
        (true, .failed, SpotsMapKitStrings.Discover.spots(1)),
    ] as [(Bool, Sync, String?)])
    func `the header counts spots only once they're known`(spots: Bool, sync: Sync, count: String?) async throws {
        UIView.followLayoutDirection()
        try await withModel(spots: spots, sync: sync) { model in
            try expectHeader(of: DiscoverSheetController(model: model), count: count)
        }
    }

    @Test
    func `the header of an empty place says nothing about spots that failed to load`() async throws {
        UIView.followLayoutDirection()
        try await withModel(spots: true, sync: .failed) { model in
            // WORKAROUND: Drawn with spots first: a failure right after the spinner shows a toast, which needs a scene.
            let sheet = DiscoverSheetController(model: model)
            try expectHeader(of: sheet, count: SpotsMapKitStrings.Discover.spots(1))

            var elsewhere = Self.area
            elsewhere.center.latitude += 1
            model.regionChanged(elsewhere, showing: elsewhere, byUser: true)
            await wait { model.citySpots.isEmpty }

            #expect(model.content == .failed)
            try expectHeader(of: sheet, count: nil)
        }
    }

    @Test
    func `collection cards stay above the spinner`() async throws {
        UIView.followLayoutDirection()
        try await withModel(cards: true, sync: .running) { model in
            await wait { !model.collectionCards.isEmpty }
            let sheet = DiscoverSheetController(model: model)
            sheet.loadViewIfNeeded()
            sheet.updateProperties()

            let list = try #require(sheet.view.descendant(UICollectionView.self))
            let message = try #require(sheet.view.descendant(UIContentUnavailableView.self))
            #expect(list.numberOfSections == 1)
            #expect(!message.isHidden)
        }
    }

    private func expectHeader(of sheet: DiscoverSheetController, count: String?) throws {
        sheet.loadViewIfNeeded()
        sheet.updateProperties()
        let header = try #require(sheet.view.subviews.compactMap { $0 as? UILabel }.first)
        #expect(header.text == (["London"] + [count].compactMap(\.self)).joined(separator: " · "))
        #expect(header.accessibilityLabel == (["London"] + [count].compactMap(\.self)).joined(separator: ", "))
    }

    /// The map rests on a place whose spots are read, and the first sync is as far as `sync`.
    private func withModel(spots: Bool = false,
                           city: Bool = false,
                           cards: Bool = false,
                           sync: Sync,
                           _ body: (SpotsMapModel) async throws -> Void) async throws {
        let database = try AppDatabase.inMemory(schemas: [.spots])
        try await database.write { db in
            if spots {
                try SpotIndex.insert {
                    SpotIndex(
                        id: "s1",
                        title: "Ledge",
                        kind: .street,
                        condition: .skateable,
                        cityID: nil,
                        latitude: 51.5,
                        longitude: -0.12,
                        version: 1,
                    )
                }
                .execute(db)
            }
            if city {
                try City.insert {
                    City(
                        id: "oslo",
                        slug: "oslo",
                        name: "Oslo",
                        countryCode: "NO",
                        minLatitude: 59.8,
                        minLongitude: 10.6,
                        maxLatitude: 60,
                        maxLongitude: 10.9,
                    )
                }
                .execute(db)
            }
            if cards {
                try SpotCollection.insert { Self.collection }.execute(db)
            }
        }
        let api = SpotsAPIManager(
            syncPage: { cursor, _ in
                switch sync {
                case .running:
                    for await _ in AsyncStream<Void>.makeStream().stream { }
                    throw CancellationError()

                case .failed:
                    throw SpotsAPIError.offline

                case .synced:
                    return SyncPage(items: [], tombstones: [], nextCursor: cursor, hasMore: false, resetRequired: false)
                }
            },
            details: { SpotDetailsPage(spots: [], missing: $0) },
            cities: { [] },
            vote: { _, _ in throw SpotsAPIError.rejected },
        )
        let engine = SpotSyncEngine(api: api, database: database)
        let session = SpotsSession(
            engine: engine,
            fetcher: DetailFetcher(api: api, engine: engine, database: database),
            api: api,
        )
        try await withDependencies {
            $0.defaultDatabase = database
        } operation: {
            let model = makeModel(session: session)
            model.regionChanged(Self.area, showing: Self.area, byUser: true)
            await wait { model.place != nil && model.citySpots.isEmpty != spots }
            let syncing = Task { await session.syncNow() }
            if sync == .running {
                await wait { session.isSyncing }
            } else {
                await syncing.value
            }
            try await body(model)
            await engine.reset()
            await syncing.value
        }
    }

    private func makeModel(session: SpotsSession) -> SpotsMapModel {
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.spotsSession.register { session }
        container.geocodingManager.register {
            GeocodingManager(address: { _ in nil }, place: { _ in PlaceName(city: "London", region: nil) })
        }
        return SpotsMapModel()
    }

    private func wait(until isReady: () -> Bool) async {
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        var iterator = changes.makeAsyncIterator()
        while !withObservationTracking(isReady, onChange: { change.yield() }) {
            await iterator.next()
        }
    }
}

extension UIView {
    fileprivate func descendant<View: UIView>(_ type: View.Type) -> View? {
        self as? View ?? subviews.lazy.compactMap { $0.descendant(type) }.first
    }
}
