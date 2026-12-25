import FactoryKit
import ImageKit
import Testing
import UIKit
@testable import CollectionDetailKit

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CoverCellTests {
    private static var row: UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = "Local Ledge"
        return content
    }

    @Test
    func `a slow cover doesn't replace the next row's when both have the same title`() async throws {
        let (slow, release) = AsyncStream.makeStream(of: Void.self)
        let container = Container.shared
        container.manager.push()
        defer { container.manager.pop() }
        container.imageLoader.register {
            ImageLoader(
                image: { _, _ in throw CancellationError() },
                photo: { url, _ in
                    if url.absoluteString.contains("first") {
                        for await _ in slow {
                            break
                        }
                    }
                    return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
                },
            )
        }
        let covers = CoverImages()
        let cell = CoverCell()

        cell.contentConfiguration = Self.row
        cell.loadCover("first", from: covers, scale: 1)
        let first = try #require(cell.loading)
        cell.contentConfiguration = Self.row
        cell.loadCover("second", from: covers, scale: 1)
        await cell.loading?.value
        let shown = try #require((cell.contentConfiguration as? UIListContentConfiguration)?.image)
        release.yield()
        await first.value

        #expect((cell.contentConfiguration as? UIListContentConfiguration)?.image === shown)
    }

}
