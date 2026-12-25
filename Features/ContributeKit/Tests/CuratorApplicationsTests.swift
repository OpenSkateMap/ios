import FactoryKit
import Foundation
import Observation
import ReviewKit
import Testing
import UIKit
@testable import ContributeKit

// MARK: - CuratorApplicationsTests

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CuratorApplicationsTests {

    // MARK: Static Properties

    private static let application = CuratorApplication(
        id: "a1",
        applicantName: "Local Rider",
        applicantUsername: "rider",
        cityName: "London",
        spotsOnMap: 12,
        rejectsLast90Days: 1,
        note: "",
        createdAt: Date(timeIntervalSince1970: 1_791_590_400),
    )

    // MARK: Functions

    @Test
    func `a failed load says so, and Try Again loads once however often it's tapped`() async throws {
        let server = FakeApplications()
        let controller = openedList(from: server)
        var requests = server.requests.makeAsyncIterator()
        await requests.next()
        #expect(controller.model.phase == .loading)
        #expect(state(of: controller)?.button.title == nil)

        server.answer.yield(.failure(.offline))
        let failed = await state(of: controller) { $0.phase != .loading }
        #expect(failed?.text == ContributeKitStrings.Contribute.CuratorApplications.loadFailed)
        #expect(failed?.secondaryText == ContributeKitStrings.ReviewQueue.Failed.offline)
        #expect(failed?.button.title == ContributeKitStrings.ReviewQueue.Failed.retry)

        let retry = try #require(failed?.buttonProperties.primaryAction)
        retry.performWithSender(nil, target: nil)
        retry.performWithSender(nil, target: nil)
        await requests.next()
        #expect(controller.model.phase == .loading)
        #expect(state(of: controller)?.button.title == nil)

        server.answer.yield(.success([Self.application]))
        #expect(await state(of: controller) { $0.phase != .loading } == nil)
        #expect(server.count == 2)
    }

    @Test
    func `an ended session says to sign in again`() async {
        let server = FakeApplications()
        let controller = openedList(from: server)
        server.answer.yield(.failure(.unauthorized))

        let failed = await state(of: controller) { $0.phase != .loading }
        #expect(failed?.secondaryText == ContributeKitStrings.ReviewNotice.signedOut)
    }

    @Test
    func `no applications is not a failure`() async {
        let server = FakeApplications()
        let controller = openedList(from: server)
        server.answer.yield(.success([]))

        let empty = await state(of: controller) { $0.phase != .loading }
        #expect(empty?.text == ContributeKitStrings.Contribute.CuratorApplications.empty)
        #expect(empty?.button.title == nil)
    }

    @Test
    func `leaving the screen during a retry cancels it`() async throws {
        let server = FakeApplications()
        var controller: CuratorApplicationsViewController? = openedList(from: server)
        var requests = server.requests.makeAsyncIterator()
        await requests.next()
        server.answer.yield(.failure(.offline))
        try await state(of: #require(controller)) { $0.phase != .loading }?
            .buttonProperties.primaryAction?.performWithSender(nil, target: nil)
        await requests.next()

        controller = nil

        var cancellations = server.cancellations.makeAsyncIterator()
        await cancellations.next()
    }

    private func state(of controller: CuratorApplicationsViewController) -> UIContentUnavailableConfiguration? {
        controller.updateProperties()
        return controller.contentUnavailableConfiguration as? UIContentUnavailableConfiguration
    }

    /// The state once `model` is as `isReady` wants it.
    private func state(of controller: CuratorApplicationsViewController,
                       once isReady: (CuratorApplicationsModel) -> Bool) async -> UIContentUnavailableConfiguration? {
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        var iterator = changes.makeAsyncIterator()
        while !withObservationTracking({ isReady(controller.model) }, onChange: { change.yield() }) {
            await iterator.next()
        }
        return state(of: controller)
    }

    private func openedList(from server: FakeApplications) -> CuratorApplicationsViewController {
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.curatorApplicationsAPIManager.register { server.api }
        let controller = CuratorApplicationsViewController()
        controller.loadViewIfNeeded()
        return controller
    }
}

// MARK: - FakeApplications

/// Holds each request for the list until it's told what to answer.
@MainActor
private final class FakeApplications {

    // MARK: Computed Properties

    var api: CuratorApplicationsAPIManager {
        CuratorApplicationsAPIManager(
            list: { try await self.list() },
            approve: { _ in },
            decline: { _ in },
        )
    }

    // MARK: Properties

    let requests: AsyncStream<Void>
    let cancellations: AsyncStream<Void>
    let answer: AsyncStream<Result<[CuratorApplication], ReviewAPIError>>.Continuation
    private(set) var count = 0

    private let request: AsyncStream<Void>.Continuation
    private let cancellation: AsyncStream<Void>.Continuation
    private let answers: AsyncStream<Result<[CuratorApplication], ReviewAPIError>>

    // MARK: Lifecycle

    init() {
        (requests, request) = AsyncStream.makeStream()
        (cancellations, cancellation) = AsyncStream.makeStream()
        (answers, answer) = AsyncStream.makeStream()
    }

    // MARK: Functions

    private func list() async throws -> [CuratorApplication] {
        count += 1
        request.yield()
        for await next in answers {
            return try next.get()
        }
        cancellation.yield()
        throw CancellationError()
    }
}
