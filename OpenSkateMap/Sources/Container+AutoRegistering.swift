import AccountKit
import AnalyticsKit
import APIClientKit
import AppLinkKit
import CollectionDetailKit
import CollectionsKit
import ContributeKit
import ContributionsKit
public import FactoryKit
import Foundation
import ImageKit
import LibraryMatchKit
import NotificationsKit
import OnboardingKit
import PeopleKit
import ProfileKit
import ReviewKit
import SpotDetailKit
import SpotModelKit
import SpotsKit
import SpotsMapKit
import SQLiteKit
import UIKit

extension Container: @retroactive AutoRegistering {
    public nonisolated func autoRegister() {
        // SAFETY: FactoryKit calls this inside the first resolution, which is launch, on the main thread.
        MainActor.assumeIsolated {
            userProfileScreen.register { ProfileScreens.publicProfile(userID: $0) }
            spotReportScreen.register { ProfileScreens.reportSpot(id: $0) }
            addVideoScreen.register { AddVideoSheet.make(spotID: $0.spotID, spotTitle: $0.spotTitle) }
            suggestEditScreen.register { NewSpotSheetController(editing: $0.spot, libraryPhotoIDs: $0.libraryPhotoIDs) }
            addSpotScreen.register { NewSpotSheetController() }
            collectionPickerScreen.register { CollectionScreens.picker(spotID: $0) }
            collectionsListScreen.register { CollectionScreens.list() }
            introductionScreen.register { OnboardingViewController.make(store: Container.shared.onboardingStore()) }
            introductionMapDemo.register { MapDemoView { SpotPageDemoView(spot: $0, detail: $1, city: $2) } }
            introductionNewSpotDemo.register { NewSpotDemoView() }
            userCollectionsScreen.register { CollectionScreens.publicCollections(of: $0) }
            appLinkOpener.register { AppLinkOpener { Container.shared.appLinks().open($0) } }
            discoverCollectionsScreen.register { CollectionScreens.listSheet() }
            discoverCollectionScreen.register { CollectionScreens.collection(id: $0) }
            newCollectionScreen.register { CollectionScreens.newCollection() }
            publishedSpotHandler.register {
                PublishedSpotHandler { visibility in
                    switch visibility {
                    case .public: await Container.shared.spotsSession().syncNow()
                    case .private: await Container.shared.collectionsSession().syncNow()
                    }
                }
            }
            backgroundTime.register { .application }
            spotDetailsLoader.register {
                SpotDetailsLoader { ids in await Container.shared.spotsSession().loadDetails(ids) }
            }
            blocksChangedHandler.register {
                BlocksChangedHandler { await Container.shared.spotsSession().refreshDetails() }
            }
            databaseSchemas.register { [.spots, .contributions, .people, .review, .libraryMatches] }
            libraryMatchAccount.register { { Container.shared.sessionCredentials().accountID() } }
            sessionCredentials.register {
                SessionCredentials(
                    token: { await MainActor.run { Container.shared.authSession().sessionToken } },
                    refused: { token in await MainActor.run { Container.shared.authSession().sessionRefused(token: token) } },
                    doNotTrack: { !Container.shared.analyticsManager().isEnabled() },
                    accountID: {
                        guard case .signedIn(let account) = Container.shared.authSession().phase else {
                            return nil
                        }
                        return account.id
                    },
                )
            }
            accountEndHandler.register {
                AccountEndHandler {
                    Container.shared.notificationsManager().signOut()
                    Container.shared.analyticsManager().reset()
                    // INVARIANT: API answers, images and clips (private spots', collections') are per account; never serve the next one.
                    URLCache.shared.removeAllCachedResponses()
                    Container.shared.imageCaches().removeAll()
                    // INVARIANT: Taken before the account scope resets: the ended account's writes still on the way are fenced off.
                    let contributor = Container.shared.contributorSession()
                    Task {
                        await Container.shared.clipCache().removeAll()
                        await Container.shared.syncEngine().reset()
                        await Container.shared.contributionsOutbox().reset()
                        await contributor.reset()
                        await Container.shared.collectionsSync().reset()
                        await Container.shared.peopleStore().reset()
                        await Container.shared.reviewQueueStore().clear()
                        // INVARIANT: A failure leaves rows no other account reads, and the next scan deletes them.
                        try? await Container.shared.libraryMatchEngine().reset()
                    }
                }
            }
            #if DEBUG
            registerPreviewAuth()
            registerLocalAPI()
            #endif
        }
    }

    #if DEBUG
    @MainActor
    private func registerPreviewAuth() {
        for argument in [LaunchArgument.previewAuth, LaunchArgument.previewSignedIn] {
            appleSignInManager.onArg(argument) { .preview }
            googleSignInManager.onArg(argument) { .preview }
            authAPIManager.onArg(argument) { .preview }
            agentConnectionsManager.onArg(argument) { .preview }
        }
        keychainManager.onArg(LaunchArgument.previewAuth) { .inMemory() }
        keychainManager.onArg(LaunchArgument.previewSignedIn) { .preview(signedInAs: .preview) }
    }

    @MainActor
    private func registerLocalAPI() {
        let defaults = UserDefaults.standard
        if let value = defaults.string(forKey: LaunchArgument.apiBaseURL), let url = URL(string: value) {
            apiServerURL.register { url }
        }
        if let value = defaults.string(forKey: LaunchArgument.imagesBaseURL), let url = URL(string: value) {
            photoURLBuilder.register { PhotoURLBuilder(baseURL: url) }
        }
        if let token = defaults.string(forKey: LaunchArgument.debugToken) {
            keychainManager.register { .signedIn(token: token) }
        }
    }
    #endif
}
