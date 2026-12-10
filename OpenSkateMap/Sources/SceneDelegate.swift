import AccountKit
import AppLinkKit
import CollectionsKit
import ContributionsKit
import FactoryKit
import ImageKit
import LibraryMatchKit
import Observation
import OnboardingKit
import PeopleKit
import ProfileKit
import SpotsKit
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    // MARK: Properties

    var window: UIWindow?

    @Injected(\.authSession) private var authSession
    @Injected(\.appLinks) private var appLinks
    private var watchingSignIn: Task<Void, Never>?

    // MARK: Lifecycle

    isolated deinit {
        watchingSignIn?.cancel()
    }

    // MARK: Functions

    func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }
        for activity in connectionOptions.userActivities {
            open(activity)
        }
        for context in connectionOptions.urlContexts {
            open(context.url)
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(LaunchArgument.resetOnboarding) {
            Container.shared.onboardingStore().setWelcomeSeen(false)
        }
        #endif
        ColorScheme.current.apply(to: windowScene)
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = RootViewController()
        window.makeKeyAndVisible()
        self.window = window
        sweepClips()
        watchSignIn()
    }

    func scene(_: UIScene, continue userActivity: NSUserActivity) {
        open(userActivity)
    }

    func scene(_: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        for context in contexts {
            open(context.url)
        }
    }

    func sceneWillEnterForeground(_: UIScene) {
        refreshAccountData()
    }

    func sceneDidEnterBackground(_: UIScene) {
        sweepClips()
    }

    /// A sign-in after launch brings the same refresh as coming back to the foreground, so the tabs aren't empty.
    private func watchSignIn() {
        watchingSignIn = Task { [weak self, authSession] in
            var signedInID: Account.ID?
            var isFirst = true
            for await phase in Observations({ authSession.phase }) {
                let id: Account.ID? =
                    if case .signedIn(let account) = phase {
                        account.id
                    } else {
                        nil
                    }
                if !isFirst, let id, id != signedInID {
                    self?.refreshAccountData()
                }
                signedInID = id
                isFirst = false
            }
        }
    }

    private func refreshAccountData() {
        Task {
            guard case .signedIn(let account) = authSession.phase else {
                return
            }
            async let refreshed: Void = authSession.refreshAccount()
            async let contributions: Void = Container.shared.contributionsSession().refresh()
            async let stats = Container.shared.contributorSession().refresh()
            async let collections: Void = Container.shared.collectionsSession().syncNow(joining: true)
            async let profile = try? Container.shared.profileSession().load(account.id)
            await Container.shared.spotsSession().syncNow(joining: true)
            // INVARIANT: After the spots, so new ones are matched too.
            async let libraryMatches: Void = Container.shared.libraryMatchSession().refresh()
            await refreshed
            await contributions
            _ = await stats
            await collections
            _ = await profile
            await libraryMatches
        }
    }

    private func sweepClips() {
        let clips = Container.shared.clipCache()
        Task { @concurrent in
            await clips.sweep()
        }
    }

    private func open(_ activity: NSUserActivity) {
        guard activity.activityType == NSUserActivityTypeBrowsingWeb, let url = activity.webpageURL else {
            return
        }
        open(url)
    }

    private func open(_ url: URL) {
        guard let link = AppLink(url: url) else {
            return
        }
        appLinks.open(link)
    }
}
