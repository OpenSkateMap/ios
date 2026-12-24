import CoreLocation
import CustomDump
import Foundation
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
@testable import LibraryMatchKit

// MARK: - PlacePhotosTests

@MainActor
@Suite(.timeLimit(.minutes(1)))
final class PlacePhotosTests {

    // MARK: Static Properties

    private static let place = CLLocationCoordinate2D(latitude: 41.4113, longitude: 2.2203)

    // MARK: Properties

    private let library = FakePhotoLibrary()
    private let suiteName = UUID().uuidString
    private let defaults: UserDefaults
    private let session: LibraryMatchSession

    // MARK: Lifecycle

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        let engine = try LibraryMatchEngine(
            database: AppDatabase.inMemory(schemas: [.spots, .libraryMatches]),
            library: library.library,
            classifier: library.classifier,
        )
        session = LibraryMatchSession(engine: engine, library: library.library, defaults: defaults) { "skater" }
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: Functions

    @Test
    func `it asks only on a tap, then shows the photos from the place, newest first`() async {
        addPhotos()
        let photos = makePhotos()
        expectNoDifference(photos.state, .hidden)

        photos.look(at: Self.place)
        await wait(for: .notAsked, in: photos)
        expectNoDifference(library.prompts, 0)

        await photos.askForAccess()

        await waitForPhotos(["new", "old"], isLimited: false, in: photos)
        expectNoDifference(library.prompts, 1)
    }

    @Test
    func `declining the prompt says nothing more there, and the next spot says access is off`() async {
        library.answerPrompt(with: .denied)
        let photos = makePhotos()
        photos.look(at: Self.place)
        await wait(for: .notAsked, in: photos)

        await photos.askForAccess()
        expectNoDifference(photos.state, .hidden)

        photos.look(at: nil)
        photos.look(at: Self.place)
        await wait(for: .denied, in: photos)
    }

    @Test
    func `an invitation put away stays away, but photos still show once there's access`() async {
        addPhotos()
        let first = makePhotos()
        first.look(at: Self.place)
        await wait(for: .notAsked, in: first)
        first.dismiss()
        expectNoDifference(first.state, .hidden)

        library.setAccess(.full)
        let second = makePhotos()
        second.look(at: Self.place)
        await waitForPhotos(["new", "old"], isLimited: false, in: second)
    }

    @Test
    func `a place without photos is mentioned only when only some photos are shared`() async {
        addPhotos()
        library.setAccess(.limited)
        library.share(["far"])
        let photos = makePhotos()

        photos.look(at: Self.place)

        await wait(for: .nothingFound(isLimited: true), in: photos)
    }

    @Test
    func `sharing more photos shows those from the place`() async {
        addPhotos()
        library.setAccess(.limited)
        library.share(["far"])
        let photos = makePhotos()
        photos.look(at: Self.place)
        await wait(for: .nothingFound(isLimited: true), in: photos)

        library.share(["far", "new"])
        photos.lookAgain()

        await waitForPhotos(["new"], isLimited: true, in: photos)
    }

    @Test
    func `a moved pin shows the new place's photos without reading the library again`() async {
        addPhotos()
        library.setAccess(.full)
        let photos = makePhotos()
        photos.look(at: Self.place)
        await waitForPhotos(["new", "old"], isLimited: false, in: photos)

        photos.look(at: CLLocationCoordinate2D(latitude: 41.42, longitude: 2.2203))

        await waitForPhotos(["far"], isLimited: false, in: photos)
        expectNoDifference(library.reads, ["all"])
    }

    private func makePhotos() -> PlacePhotos {
        PlacePhotos(session: session, library: library.library, defaults: defaults)
    }

    private func addPhotos() {
        let taken = Date(timeIntervalSince1970: 1_780_000_000)
        library.add(LibraryAsset(id: "old", latitude: 41.4113, longitude: 2.2203, takenAt: taken))
        library.add(LibraryAsset(id: "new", latitude: 41.4117, longitude: 2.2203, takenAt: taken.addingTimeInterval(86400)))
        library.add(LibraryAsset(id: "far", latitude: 41.42, longitude: 2.2203, takenAt: taken))
    }

    private func wait(for state: PlacePhotos.State, in photos: PlacePhotos) async {
        for await current in Observations({ photos.state }) where current == state {
            return
        }
    }

    private func waitForPhotos(_ ids: [String], isLimited: Bool, in photos: PlacePhotos) async {
        for await state in Observations({ photos.state }) {
            if case .found(let assets, let limited) = state, limited == isLimited, assets.map(\.id) == ids {
                return
            }
        }
    }
}
