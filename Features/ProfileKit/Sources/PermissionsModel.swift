import FactoryKit
import LibraryMatchKit
import LocationKit
import NotificationsKit
import Observation

// MARK: - PermissionsModel

/// What iOS lets the app use, read without asking; it asks only when the person taps.
@MainActor
@Observable
final class PermissionsModel {

    // MARK: Types

    enum Access: Equatable {
        case notAsked
        case allowed
        case limited
        case denied
    }

    // MARK: Computed Properties

    var isLibraryEnabled: Bool {
        library.isEnabled
    }

    /// From Your Photos is on but iOS took photo access away.
    var photosNeedAttention: Bool {
        library.isEnabled && photos == .denied
    }

    // MARK: Properties

    private(set) var location: Access?
    private(set) var photos: Access?
    private(set) var notifications: Access?

    @ObservationIgnored @Injected(\.locationManager) private var locationManager
    @ObservationIgnored @Injected(\.photoLibrary) private var photoLibrary
    @ObservationIgnored @Injected(\.notificationsManager) private var notificationsManager
    @ObservationIgnored @Injected(\.libraryMatchSession) private var library

    // MARK: Static Functions

    /// Reading photo access can wait on the photos daemon, which would hold the main thread up.
    @concurrent
    private nonisolated static func photoAccess(_ library: PhotoLibrary) async -> PhotoAccess {
        library.access()
    }

    private static func access(_ permission: LocationPermission) -> Access {
        switch permission {
        case .notAsked: .notAsked
        case .allowed: .allowed
        case .denied: .denied
        }
    }

    private static func access(_ access: PhotoAccess) -> Access {
        switch access {
        case .notDetermined: .notAsked
        case .full: .allowed
        case .limited: .limited
        case .denied: .denied
        }
    }

    private static func access(_ permission: NotificationPermission) -> Access {
        switch permission {
        case .notAsked: .notAsked
        case .allowed: .allowed
        case .denied: .denied
        }
    }

    // MARK: Functions

    func refresh() async {
        location = Self.access(locationManager.permission())
        photos = await Self.access(Self.photoAccess(photoLibrary))
        notifications = await Self.access(notificationsManager.permission())
    }

    func askForLocation() async {
        _ = try? await locationManager.currentLocation()
        location = Self.access(locationManager.permission())
    }

    func askForPhotos() async {
        photos = await Self.access(photoLibrary.requestAccess())
        Task { [library] in await library.refresh() }
    }

    func askForNotifications() async {
        notifications = await Self.access(notificationsManager.requestPermission())
    }

    func setLibraryEnabled(_ isEnabled: Bool) async {
        await library.setEnabled(isEnabled)
    }
}
