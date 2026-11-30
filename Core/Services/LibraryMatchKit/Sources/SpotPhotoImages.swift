public import ImageKit
public import UIKit

// MARK: - SpotPhotoImages

/// A spot's photos as the map shows them, to tell whether a library photo is already one of them.
public struct SpotPhotoImages: Sendable {
    /// The photo `key`'s card variant; nil when it can't be loaded (offline, or no photo domain).
    public var image: @Sendable (_ key: String) async -> UIImage?

    public init(image: @escaping @Sendable (_ key: String) async -> UIImage?) {
        self.image = image
    }
}

extension SpotPhotoImages {
    public static let none = SpotPhotoImages { _ in nil }

    /// The card variant at 3x, 1080 px wide, through the app's image pipeline: the screen's own cards share it, and its
    /// disk cache keeps it. Measured, a library photo printed at 512 px compares best with this size.
    public static func live(urls: PhotoURLBuilder, loader: ImageLoader) -> SpotPhotoImages {
        SpotPhotoImages { key in
            guard let url = urls.url(for: key, size: .card, scale: 3) else {
                return nil
            }
            return try? await loader.photo(url, .card)
        }
    }
}
