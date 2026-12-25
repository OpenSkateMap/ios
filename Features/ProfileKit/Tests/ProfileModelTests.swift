import AccountKit
import CustomDump
import FactoryKit
import Foundation
import PeopleKit
import PhotoUploadKit
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
import UIKit
@testable import ProfileKit

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct ProfileModelTests {

    // MARK: Static Properties

    private static let account = Account(
        id: "me",
        name: "Local Rider",
        email: "rider@example.com",
        role: .user,
        createdAt: Date(timeIntervalSince1970: 1_791_590_400),
    )

    nonisolated private static let other = PublicProfile(
        id: "other",
        name: "Other Skater",
        username: "other",
        bio: "",
        stats: PublicProfile.Stats(submitted: 1, approved: 1, cities: 1),
        joinedAt: Date(timeIntervalSince1970: 1_791_590_400),
    )

    private static func textFields(in view: UIView) -> [UITextField] {
        view.subviews.flatMap { ($0 as? UITextField).map { [$0] } ?? textFields(in: $0) }
    }

    // MARK: Functions

    @Test
    func `a profile that failed keeps its message while a retry runs`() async throws {
        let (asked, ask) = AsyncStream.makeStream(of: Void.self)
        let (answers, answer) = AsyncStream.makeStream(of: Result<PublicProfile, PeopleAPIError>.self)
        try await withEnvironment(profile: { _ in
            ask.yield()
            for await result in answers {
                return try result.get()
            }
            throw PeopleAPIError.offline
        }) {
            var requests = asked.makeAsyncIterator()
            let model = PublicProfileModel(userID: Self.other.id)
            answer.yield(.failure(.offline))
            await model.load()
            _ = await requests.next()
            expectNoDifference(model.phase, .failed(PeopleAPIError.offline.message))

            async let retry: Void = model.load()
            _ = await requests.next()
            expectNoDifference(model.phase, .failed(PeopleAPIError.offline.message))
            expectNoDifference(model.isLoading, true)

            answer.yield(.success(Self.other))
            await retry
            expectNoDifference(model.phase, .loaded)
            expectNoDifference(model.isLoading, false)
        }
    }

    @Test
    func `pulling Edit Profile down while it saves doesn't offer to discard`() async throws {
        let (asked, ask) = AsyncStream.makeStream(of: Void.self)
        let (answers, answer) = AsyncStream.makeStream(of: Void.self)
        try await withEnvironment(updateMyProfile: { _ in
            ask.yield()
            for await _ in answers {
                break
            }
            return Self.other
        }) {
            let editor = EditProfileViewController(profile: Self.other)
            // WORKAROUND: Tests have no window scene, and UIWindow's initializers without one are deprecated.
            let window = try #require((UIWindow.self as NSObject.Type).init() as? UIWindow)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = editor
            window.isHidden = false
            let name = try #require(Self.textFields(in: editor.view).first)
            name.text = "Renamed"
            name.sendActions(for: .editingChanged)
            editor.navigationItem.rightBarButtonItem?.primaryAction?.performWithSender(nil, target: nil)
            var requests = asked.makeAsyncIterator()
            _ = await requests.next()

            editor.presentationControllerDidAttemptToDismiss(
                UIPresentationController(presentedViewController: editor, presenting: nil)
            )

            #expect(editor.presentedViewController == nil)
            answer.yield()
        }
    }

    private func withEnvironment(profile: @escaping @Sendable (String) async throws -> PublicProfile = { _ in Self.other },
                                 updateMyProfile: @escaping @Sendable (ProfileUpdate) async throws -> PublicProfile = { _ in
                                     Self.other
                                 },
                                 _ body: () async throws -> Void) async throws {
        let database = try AppDatabase.inMemory(schemas: [.people])
        let store = PeopleStore(database: database, now: { Date(timeIntervalSince1970: 1_791_590_400) })
        let api = PeopleAPIManager(
            profile: profile,
            updateMyProfile: updateMyProfile,
            blockedUsers: { [] },
            setBlocked: { _, _ in },
            report: { _ in },
        )

        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.database.register { database }
        container.authSession.register {
            AuthSession(
                apple: .preview,
                google: .preview,
                api: .preview,
                keychain: .preview(signedInAs: Self.account),
                endAccountScope: { },
            )
        }
        container.profileSession.register {
            ProfileSession(api: api, photos: .preview, store: store, viewerID: { Self.account.id })
        }
        try await withDependencies {
            $0.defaultDatabase = database
        } operation: {
            try await body()
        }
    }
}
