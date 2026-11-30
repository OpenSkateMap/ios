import AccountKit
import FactoryKit
import LibraryMatchKit
import NotificationsKit
import Observation
import PeopleKit
import SQLiteData
import SQLiteKit

@MainActor
@Observable
final class ProfileModel {

    // MARK: Computed Properties

    var account: Account? {
        guard case .signedIn(let account) = authSession.phase else {
            return nil
        }
        return account
    }

    var profile: PublicProfile? {
        storedProfile
    }

    /// iOS has them off; not asked yet isn't a problem.
    var notificationsNeedAttention: Bool {
        notificationPermission == .denied
    }

    /// From Your Photos is on but iOS took photo access away.
    var permissionsNeedAttention: Bool {
        librarySession.phase == .denied
    }

    /// Off while iOS has them off, or while every kind last loaded is off.
    var notificationsAreOn: Bool {
        notificationPermission == .allowed && anyTopicIsOn != false
    }

    // MARK: Properties

    private(set) var isDeletingAccount = false
    private(set) var loadFailed = false
    private(set) var notificationPermission: NotificationPermission?
    /// Nil before the choices have ever loaded for this account.
    private(set) var anyTopicIsOn: Bool?

    @ObservationIgnored @Fetch private var storedProfile: PublicProfile?
    @ObservationIgnored private var observedID: String?
    @ObservationIgnored @Injected(\.authSession) private var authSession
    @ObservationIgnored @Injected(\.profileSession) private var profileSession
    @ObservationIgnored @Injected(\.notificationsManager) private var notifications
    @ObservationIgnored @Injected(\.libraryMatchSession) private var librarySession

    // MARK: Lifecycle

    init() {
        let account = Container.shared.profileSession().accountID
        observedID = account
        _storedProfile = Fetch(wrappedValue: nil, ProfileRequest(personID: account ?? "", account: account))
    }

    // MARK: Functions

    /// Throws for the caller that asks (a pull to refresh); the screen's own refresh ignores it.
    func load() async throws {
        guard let account else {
            return
        }
        do {
            if observedID != account.id {
                observedID = account.id
                try await $storedProfile.load(
                    ProfileRequest(personID: account.id, account: account.id),
                    scheduler: .backgroundRead,
                )
            }
            try await profileSession.load(account.id)
            loadFailed = false
        } catch {
            loadFailed = true
            throw error
        }
    }

    func refreshSettings() async {
        anyTopicIsOn = notifications.cachedTopics().map { $0.contains(where: \.isOn) }
        notificationPermission = await notifications.permission()
    }

    func signOut() async {
        await authSession.signOut()
    }

    func deleteAccount() async throws {
        guard !isDeletingAccount else {
            return
        }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        try await authSession.deleteAccount()
    }
}
