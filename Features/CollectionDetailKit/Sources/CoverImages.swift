import ComponentKit
import FactoryKit
import ImageKit
import SpotModelKit
import UIKit

@MainActor
struct CoverImages {

    // MARK: Static Properties

    static let side: CGFloat = 48

    // MARK: Properties

    @Injected(\.imageLoader) private var loader
    @Injected(\.photoURLBuilder) private var urls

    // MARK: Static Functions

    /// A spot's row until its cover loads: the cover's ThumbHash colour, or the spot's art when it has no photo.
    static func placeholder(for spot: SpotIndex, traits: UITraitCollection) -> UIImage {
        let size = CGSize(width: side, height: side)
        let color = spot.coverThumbhash.flatMap { ThumbHashRenderer.averageColor(base64: $0) }
        if color == nil, spot.coverKey == nil {
            return SpotArtView.image(spot.kind, size: size, scale: traits.displayScale)
        }
        let fill = color ?? spot.kind.tint
        // INVARIANT: Drawn for both appearances, so a row kept across a switch to dark mode follows it.
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let styled = traits.modifyingTraits { $0.userInterfaceStyle = style }
            let image = UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: styled)).image { _ in
                fill.resolvedColor(with: styled).setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10).fill()
            }
            asset.register(image, with: UITraitCollection(userInterfaceStyle: style))
        }
        return asset.image(with: traits)
    }

    static func tile(for face: CollectionFace, side: CGFloat = side, traits: UITraitCollection) -> UIImage {
        let tones = face.look.color.tones(for: traits)
        return UIImage.tile(
            glyph: UIImage(systemName: face.pictureSymbol),
            fill: .gradient([tones.center, tones.edge]),
            side: side,
            glyphScale: 0.5,
            traitCollection: traits,
        )
    }

    // MARK: Functions

    func cover(key: String?, scale: CGFloat) async -> UIImage? {
        guard let key, let url = urls.url(for: key, size: .pin, scale: scale) else {
            return nil
        }
        guard let image = try? await loader.photo(url, .pin) else {
            return nil
        }
        let size = CGSize(width: Self.side, height: Self.side)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10).addClip()
            let ratio = max(size.width / image.size.width, size.height / image.size.height)
            let drawn = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            image.draw(in: CGRect(
                x: (size.width - drawn.width) / 2,
                y: (size.height - drawn.height) / 2,
                width: drawn.width,
                height: drawn.height,
            ))
        }
    }
}
