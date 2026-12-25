import ContributionsKit
import CustomDump
import FactoryKit
import Foundation
import PhotoUploadKit
import SpotModelKit
import SQLiteData
import SQLiteKit
import Testing
import UIKit
@testable import ContributeKit

// MARK: - NewSpotVideoIntakeTests

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct NewSpotVideoIntakeTests {
    @Test
    func `a video that arrives under another sheet waits for it to close`() async throws {
        let database = try AppDatabase.inMemory(schemas: [.spots, .contributions])
        let files = OutboxFiles(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let outbox = ContributionsOutbox(api: .preview, photos: .preview, database: database, files: files)
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.contributionsSession.register { ContributionsSession(outbox: outbox, photos: .preview) }
        try await withDependencies {
            $0.defaultDatabase = database
        } operation: {
            let (events, event) = AsyncStream.makeStream(of: CoveredForm.Event.self)
            let form = CoveredForm()
            // WORKAROUND: Tests have no window scene, and UIWindow's initializers without one are deprecated.
            let window = try #require((UIWindow.self as NSObject.Type).init() as? UIWindow)
            window.addSubview(form.view)
            form.event = event
            let model = NewSpotModel()
            let ids = model.beginPhotos(1, videos: [0])
            let intake = NewSpotVideoIntake(model: model, presenter: form)
            var iterator = events.makeAsyncIterator()

            intake.begin(ids) { event.yield(.finished) }
            intake.receive(URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mov"), for: ids[0])

            #expect(await iterator.next() == .looked)
            try #require(await iterator.next() == .looked)
            expectNoDifference(model.form.photos.map(\.id), ids)

            model.removePhoto(ids[0])
            while let next = await iterator.next(), next != .finished { }
        }
    }
}

// MARK: - CoveredForm

private final class CoveredForm: UIViewController {

    // MARK: Types

    enum Event {
        case looked
        case finished
    }

    // MARK: Overridden Properties

    override var presentedViewController: UIViewController? {
        event?.yield(.looked)
        return cover
    }

    // MARK: Properties

    var event: AsyncStream<Event>.Continuation?

    private let cover = UIViewController()
}
