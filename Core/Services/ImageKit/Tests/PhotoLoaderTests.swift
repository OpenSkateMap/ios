import FactoryKit
import Foundation
import Nuke
import Synchronization
import Testing
import UIKit
@testable import ImageKit

// MARK: - PhotoLoaderTests

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PhotoLoaderTests {
    @Test
    func `a photo that failed to load is asked for again the next time it's shown`() async {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in }
        let data = FlakyDataLoader(answers: [nil, png])
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.imagePipeline.register {
            ImagePipeline {
                $0.dataLoader = data
                $0.imageCache = nil
            }
        }
        let loader = PhotoLoader()
        let imageView = UIImageView()

        loader.show(key: "photos/a.jpg", thumbhash: nil, size: .pin, scale: 1, in: imageView)
        await loader.loading?.value
        #expect(imageView.image == nil)
        loader.show(key: "photos/a.jpg", thumbhash: nil, size: .pin, scale: 1, in: imageView)
        await loader.loading?.value

        #expect(imageView.image != nil)
    }
}

// MARK: - FlakyDataLoader

/// Answers each request with the next of `answers`; nil fails as a dropped connection would.
private final class FlakyDataLoader: DataLoading {

    // MARK: Properties

    private let answers: Mutex<[Data?]>

    // MARK: Lifecycle

    init(answers: [Data?]) {
        self.answers = Mutex(answers)
    }

    // MARK: Functions

    func loadData(with request: URLRequest,
                  didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
                  completion: @escaping @Sendable (Error?) -> Void) -> any Cancellable {
        if let url = request.url, let data = answers.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) {
            didReceiveData(
                data,
                URLResponse(url: url, mimeType: "image/png", expectedContentLength: data.count, textEncodingName: nil),
            )
            completion(nil)
        } else {
            completion(URLError(.networkConnectionLost))
        }
        return Finished()
    }
}

// MARK: - Finished

private final class Finished: Cancellable {
    func cancel() { }
}
