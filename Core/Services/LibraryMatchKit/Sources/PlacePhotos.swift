public import CoreLocation
import FactoryKit
public import Foundation
public import Observation
public import UIKit

// MARK: - PlacePhotos

/// The person's photos taken around a place that isn't on the map yet, for New Spot to suggest: read on the device,
/// never stored. Asks for access only from `askForAccess()`.
@MainActor
@Observable
public final class PlacePhotos {

    // MARK: Types

    public enum State: Equatable, Sendable {
        /// Nothing to say: no place yet, turned off in settings, waved away, declined just now, or no photos from there.
        case hidden
        case notAsked
        case denied
        case looking
        /// Newest first.
        case found([LibraryAsset], isLimited: Bool)
        /// Said only when the person asked for them here, or shares only some photos.
        case nothingFound(isLimited: Bool)
    }

    private enum Search {
        case idle
        case looking(Task<Void, Never>)
        case done([LibraryAsset])
    }

    // MARK: Static Properties

    /// Wider than the matcher's 50 m: a new pin is rough, and the person picks which photos show the spot.
    private nonisolated static let radiusMeters = 75.0
    private nonisolated static let limit = 20
    private static let dismissedKey = "libraryMatch.placePhotosDismissed"

    // MARK: Computed Properties

    public var state: State {
        guard place != nil, session.isEnabled, let access = session.access else {
            return .hidden
        }
        switch access {
        case .notDetermined:
            return isDismissed ? .hidden : .notAsked

        case .denied:
            return isDismissed || hasAsked ? .hidden : .denied

        case .limited, .full:
            let isLimited = access == .limited
            switch search {
            case .idle:
                return .hidden
            case .looking:
                return hasAsked ? .looking : .hidden
            case .done(let photos) where !photos.isEmpty:
                return .found(photos, isLimited: isLimited)
            case .done:
                return hasAsked || (isLimited && !isDismissed) ? .nothingFound(isLimited: isLimited) : .hidden
            }
        }
    }

    // MARK: Properties

    private var place: CLLocationCoordinate2D?
    private var search = Search.idle
    /// The person asked for their photos in this form, so an answer is owed even when it's "none".
    private var hasAsked = false
    private var isDismissed: Bool

    @ObservationIgnored private let session: LibraryMatchSession
    @ObservationIgnored private let library: PhotoLibrary
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var resolving: Task<Void, Never>?
    /// Every located photo, read once: a pin moved again only measures them.
    @ObservationIgnored private var located: [LibraryAsset]?

    // MARK: Lifecycle

    public init(session: LibraryMatchSession, library: PhotoLibrary, defaults: UserDefaults = .standard) {
        self.session = session
        self.library = library
        self.defaults = defaults
        isDismissed = defaults.bool(forKey: Self.dismissedKey)
    }

    public convenience init() {
        self.init(session: Container.shared.libraryMatchSession(), library: Container.shared.photoLibrary())
    }

    isolated deinit {
        resolving?.cancel()
        cancelSearch()
    }

    // MARK: Static Functions

    @concurrent
    private nonisolated static func nearest(_ photos: [LibraryAsset],
                                            to place: CLLocationCoordinate2D) async -> [LibraryAsset] {
        let band = radiusMeters / LibraryMatcher.metersPerDegreeLatitude
        let here = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let near = photos.filter { photo in
            abs(photo.latitude - place.latitude) <= band
                && here.distance(from: CLLocation(latitude: photo.latitude, longitude: photo.longitude)) <= radiusMeters
        }
        return Array(near.sorted { $0.takenAt > $1.takenAt }.prefix(limit))
    }

    // MARK: Functions

    /// The place the photos are wanted from, nil when there's none (again). Reads access without asking.
    public func look(at place: CLLocationCoordinate2D?) {
        guard place?.latitude != self.place?.latitude || place?.longitude != self.place?.longitude else {
            return
        }
        self.place = place
        resolving?.cancel()
        cancelSearch()
        guard place != nil else {
            hasAsked = false
            return
        }
        resolving = Task { [weak self, session] in
            await session.resolveAccess()
            guard !Task.isCancelled else {
                return
            }
            self?.startSearch()
        }
    }

    /// The system asks when it hasn't yet; the photos from here come first, the scan of the map's spots after them.
    public func askForAccess() async {
        hasAsked = true
        await session.requestAccess()
        startSearch()
        Task { [session] in await session.refresh() }
    }

    /// With limited access, the system's picker of the photos the person shares; then another look.
    public func editSharedPhotos(from presenter: UIViewController) async {
        await session.chooseSharedPhotos(from: presenter)
        lookAgain()
        Task { [session] in await session.refresh() }
    }

    /// Puts the invitation away for good on this device; photos still show once there's access.
    public func dismiss() {
        isDismissed = true
        hasAsked = false
        defaults.set(true, forKey: Self.dismissedKey)
    }

    /// The photos the person shares changed.
    func lookAgain() {
        hasAsked = true
        located = nil
        startSearch()
    }

    private func startSearch() {
        cancelSearch()
        guard let place, session.isEnabled, session.access == .full || session.access == .limited else {
            return
        }
        search = .looking(Task { [weak self, library, located] in
            let photos =
                if let located {
                    located
                } else {
                    await library.changes(nil).assets
                }
            let near = await Self.nearest(photos, to: place)
            guard !Task.isCancelled, let self else {
                return
            }
            self.located = photos
            search = .done(near)
        })
    }

    private func cancelSearch() {
        if case .looking(let task) = search {
            task.cancel()
        }
        search = .idle
    }
}
