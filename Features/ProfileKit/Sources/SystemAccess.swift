import FactoryKit
import LibraryMatchKit
import LocationKit
import NotificationsKit
import Observation
import UIKit

// MARK: - SystemAccess

/// What iOS lets the app use, read without asking, for one Profile stack: Profile, Permissions and Notifications read it,
/// and one watcher reads it again when the app comes back. Photos are the library session's own.
@MainActor
@Observable
final class SystemAccess {

    // MARK: Computed Properties

    var photos: PhotoAccess? {
        library.access
    }

    /// From Your Photos is on, but iOS took photo access away.
    var lostPhotos: Bool {
        library.lostAccess
    }

    var isLibraryEnabled: Bool {
        library.isEnabled
    }

    // MARK: Properties

    private(set) var location: LocationPermission?
    private(set) var notifications: NotificationPermission?
    /// Nil before the choices have ever loaded for this account.
    private(set) var anyTopicIsOn: Bool?

    @ObservationIgnored @Injected(\.locationManager) private var locationManager
    @ObservationIgnored @Injected(\.notificationsManager) private var notificationsManager
    @ObservationIgnored @Injected(\.libraryMatchSession) private var library
    @ObservationIgnored private var watchingForeground: Task<Void, Never>?

    // MARK: Lifecycle

    init() {
        watchingForeground = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                await self?.refresh()
            }
        }
    }

    isolated deinit {
        watchingForeground?.cancel()
    }

    // MARK: Static Functions

    /// Reading it can wait on the location daemon, which would hold the main thread up.
    @concurrent
    private nonisolated static func permission(_ manager: LocationManager) async -> LocationPermission {
        manager.permission()
    }

    // MARK: Functions

    func refresh() async {
        anyTopicIsOn = notificationsManager.cachedTopics().map { $0.contains(where: \.isOn) }
        location = await Self.permission(locationManager)
        notifications = await notificationsManager.permission()
        await library.resolveAccess()
    }

    func askForLocation() async {
        _ = try? await locationManager.currentLocation()
        location = await Self.permission(locationManager)
    }

    func askForPhotos() async {
        await library.findMyShots()
    }

    func askForNotifications() async {
        notifications = await notificationsManager.requestPermission()
    }

    func setLibraryEnabled(_ isEnabled: Bool) async {
        await library.setEnabled(isEnabled)
    }

    /// With limited access, the system's picker of the photos shared with the app.
    func editSharedPhotos(from presenter: UIViewController) async {
        await library.editSharedPhotos(from: presenter)
    }
}
