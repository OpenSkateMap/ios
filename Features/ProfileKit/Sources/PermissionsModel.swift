import LibraryMatchKit
import LocationKit
import NotificationsKit
import Observation
import UIKit

// MARK: - PermissionsModel

/// What iOS lets the app use, as Permissions shows it, from the Profile stack's `SystemAccess`; it asks only when the
/// person taps.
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

    var location: Access? {
        system.location.map(Self.access)
    }

    var photos: Access? {
        system.photos.map(Self.access)
    }

    var notifications: Access? {
        system.notifications.map(Self.access)
    }

    var isLibraryEnabled: Bool {
        system.isLibraryEnabled
    }

    /// From Your Photos is on but iOS took photo access away.
    var photosNeedAttention: Bool {
        system.lostPhotos
    }

    // MARK: Properties

    @ObservationIgnored private let system: SystemAccess

    // MARK: Lifecycle

    init(system: SystemAccess) {
        self.system = system
    }

    // MARK: Static Functions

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
        await system.refresh()
    }

    func askForLocation() async {
        await system.askForLocation()
    }

    func askForPhotos() async {
        await system.askForPhotos()
    }

    func askForNotifications() async {
        await system.askForNotifications()
    }

    func setLibraryEnabled(_ isEnabled: Bool) async {
        await system.setLibraryEnabled(isEnabled)
    }

    func editSharedPhotos(from presenter: UIViewController) async {
        await system.editSharedPhotos(from: presenter)
    }
}
