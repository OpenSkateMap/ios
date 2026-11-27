public import SpotModelKit
public import UIKit

// MARK: - SpotArt

/// What a spot without a photo shows: one abstract mark per kind (street, a kerb in section; plaza, a paving grid with
/// one solid slab; park, close-up chain-link; DIY, a hand-cut slab) in the kind's two colours under a fine grain, varied
/// per spot by a seed from its id. Drawn in Core Graphics at the size it's shown, one image per kind, seed, size and
/// appearance, cached.
public enum SpotArt {

    // MARK: Types

    /// The mark's geometry in points, origin top left: every measure is a fraction of the height, so a wider tile shows
    /// more slab.
    nonisolated enum Mark: Equatable {
        /// Street's kerb and DIY's cut.
        case polygon([CGPoint])
        /// Plaza: the joints, and the one slab filled solid.
        case paving(joints: [CGRect], slab: CGRect)
        /// Park: two families of bars at ±60° through the centre, each shifted by its phase of the spacing.
        case chainLink(pitch: CGFloat, width: CGFloat, phases: [CGFloat])
    }

    // MARK: Static Properties

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 24 * 1024 * 1024
        return cache
    }()

    /// 256 × 256 device pixels of white and black noise, tiled at one pixel per pixel.
    private static let grain: CGImage? = {
        let side = 256
        var random = SpotArtRandom(seed: 7)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for index in 0..<side * side {
            let value = random.next()
            let alpha = UInt8((abs(value - 0.5) * 2 * 255).rounded())
            let white = value > 0.5 ? alpha : 0
            pixels[index * 4] = white
            pixels[index * 4 + 1] = white
            pixels[index * 4 + 2] = white
            pixels[index * 4 + 3] = alpha
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else {
            return nil
        }
        return CGImage(
            width: side,
            height: side,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent,
        )
    }()

    // MARK: Static Functions

    /// The kind's slab, in each appearance: what the art mostly is, for whatever stands in for it (a sheet's tint, a
    /// photo still loading).
    public nonisolated static func slab(for kind: SpotKind) -> UIColor {
        UIColor { traits in colors(for: kind, isDark: traits.userInterfaceStyle == .dark).slab }
    }

    /// The art in `traits`' appearance, at its scale.
    public static func image(kind: SpotKind, id: String, size: CGSize, traits: UITraitCollection) -> UIImage {
        image(
            kind: kind,
            seed: seed(for: id),
            size: size,
            scale: traits.displayScale > 0 ? traits.displayScale : 3,
            isDark: traits.userInterfaceStyle == .dark,
        )
    }

    /// Both appearances in one image, for a content configuration that picks one itself.
    public static func dynamicImage(kind: SpotKind, id: String, size: CGSize, scale: CGFloat) -> UIImage {
        let seed = seed(for: id)
        let scale = scale > 0 ? scale : 3
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            asset.register(
                image(kind: kind, seed: seed, size: size, scale: scale, isDark: style == .dark),
                with: UITraitCollection { traits in
                    traits.userInterfaceStyle = style
                    traits.displayScale = scale
                },
            )
        }
        return asset.image(with: UITraitCollection(userInterfaceStyle: .light))
    }

    /// 32-bit FNV-1a over the id's UTF-8 bytes: the same spot draws the same at every size, on every device.
    nonisolated static func seed(for id: String) -> UInt32 {
        id.utf8.reduce(0x811C_9DC5) { hash, byte in (hash ^ UInt32(byte)) &* 0x0100_0193 }
    }

    /// The draws happen in this order, as in the design's reference implementation: changing it changes every spot's art.
    nonisolated static func mark(_ kind: SpotKind, seed: UInt32, size: CGSize) -> Mark {
        var random = SpotArtRandom(seed: seed)
        let width = size.width
        let height = size.height
        let center = CGPoint(x: width / 2, y: height / 2)
        switch kind {
        case .street:
            let kerb = random.between(0.36, 0.58) * width
            let top = random.between(0.44, 0.52) * height
            let step = 0.2 * height
            return .polygon([
                CGPoint(x: 0, y: height),
                CGPoint(x: 0, y: top + step),
                CGPoint(x: kerb, y: top + step),
                CGPoint(x: kerb, y: top),
                CGPoint(x: width, y: top),
                CGPoint(x: width, y: height),
            ])

        case .plaza:
            let pitch = random.between(0.3, 0.36) * height
            let joint = 0.03 * height
            let originX = center.x.truncatingRemainder(dividingBy: pitch) + random.between(-0.5, 0.5) * pitch
            let originY = center.y.truncatingRemainder(dividingBy: pitch) + random.between(-0.5, 0.5) * pitch
            var joints = [CGRect]()
            var x = originX - pitch * ceil(originX / pitch)
            while x < width + pitch {
                joints.append(CGRect(x: x - joint / 2, y: 0, width: joint, height: height))
                x += pitch
            }
            var y = originY - pitch * ceil(originY / pitch)
            while y < height + pitch {
                joints.append(CGRect(x: 0, y: y - joint / 2, width: width, height: joint))
                y += pitch
            }
            // Below the centre, clear of a badge in the top leading corner.
            let column = floor((center.x - originX) / pitch)
            let row = floor((0.55 * height - originY) / pitch)
            let slab = CGRect(x: originX + column * pitch, y: originY + row * pitch, width: pitch, height: pitch)
            return .paving(joints: joints, slab: slab)

        case .park:
            let first = random.next()
            let second = random.next()
            return .chainLink(pitch: 0.34 * height, width: 0.05 * height, phases: [first, second])

        case .diy:
            let radius = 0.38 * height
            let rotation = random.between(-0.25, 0.25)
            let corners = 5
            return .polygon((0..<corners).map { index in
                let angle = rotation + CGFloat(index) / CGFloat(corners) * 2 * .pi + random.between(-0.22, 0.22)
                let reach = radius * random.between(0.78, 1.12)
                return CGPoint(x: center.x + cos(angle) * reach * 1.15, y: center.y + sin(angle) * reach * 0.88)
            })
        }
    }

    private static func image(kind: SpotKind, seed: UInt32, size: CGSize, scale: CGFloat, isDark: Bool) -> UIImage {
        let pixels = (width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()))
        guard pixels.width > 0, pixels.height > 0 else {
            return UIImage()
        }
        let key = "\(kind.rawValue) \(seed) \(pixels.width)×\(pixels.height)@\(scale) \(isDark ? "dark" : "light")" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        let canvas = CGSize(width: CGFloat(pixels.width) / scale, height: CGFloat(pixels.height) / scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            draw(
                mark(kind, seed: seed, size: canvas),
                colors: colors(for: kind, isDark: isDark),
                size: canvas,
                in: context.cgContext,
            )
            drawGrain(alpha: isDark ? 0.06 : 0.07, scale: scale, in: context.cgContext)
        }
        cache.setObject(image, forKey: key, cost: pixels.width * pixels.height * 4)
        return image
    }

    private static func draw(_ mark: Mark, colors: (slab: UIColor, ink: UIColor), size: CGSize, in context: CGContext) {
        context.setFillColor(colors.slab.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(colors.ink.cgColor)
        switch mark {
        case .polygon(let points):
            context.addLines(between: points)
            context.closePath()
            context.fillPath()

        case .paving(let joints, let slab):
            context.fill(joints + [slab])

        case .chainLink(let pitch, let width, let phases):
            let length = hypot(size.width, size.height) * 2
            let spacing = pitch * sin(.pi / 3)
            for (direction, phase) in zip([CGFloat(1), -1], phases) {
                context.saveGState()
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: direction * .pi / 3)
                var offset = -length / 2 + phase * spacing
                while offset < length / 2 {
                    context.fill(CGRect(x: -length / 2, y: offset - width / 2, width: length, height: width))
                    offset += spacing
                }
                context.restoreGState()
            }
        }
    }

    private static func drawGrain(alpha: CGFloat, scale: CGFloat, in context: CGContext) {
        guard let grain else {
            return
        }
        context.saveGState()
        context.setAlpha(alpha)
        context.scaleBy(x: 1 / scale, y: 1 / scale)
        context.draw(grain, in: CGRect(x: 0, y: 0, width: grain.width, height: grain.height), byTiling: true)
        context.restoreGState()
    }

    /// Kinds keep apart in lightness too, for greyscale and colour blindness.
    private nonisolated static func colors(for kind: SpotKind, isDark: Bool) -> (slab: UIColor, ink: UIColor) {
        switch (kind, isDark) {
        case (.street, false): (.brand, UIColor(hex: 0x16130F))
        case (.street, true): (UIColor(hex: 0xD94A0B), UIColor(hex: 0x120F0C))
        case (.plaza, false): (UIColor(hex: 0xE7E1D6), UIColor(hex: 0x16130F))
        case (.plaza, true): (UIColor(hex: 0x3A3631), UIColor(hex: 0xE7E1D6))
        case (.park, false): (UIColor(hex: 0x6B797D), UIColor(hex: 0xF1EDE5))
        case (.park, true): (UIColor(hex: 0x3E494B), UIColor(hex: 0xE7E1D6))
        case (.diy, false): (UIColor(hex: 0x23201C), .brand)
        case (.diy, true): (UIColor(hex: 0x171513), .brand)
        }
    }
}

// MARK: - SpotArtRandom

/// mulberry32, in unsigned 32-bit arithmetic as the reference does it.
nonisolated struct SpotArtRandom {

    // MARK: Properties

    private var state: UInt32

    // MARK: Lifecycle

    init(seed: UInt32) {
        state = seed
    }

    // MARK: Functions

    /// 0 ..< 1.
    mutating func next() -> CGFloat {
        state &+= 0x6D2B_79F5
        var value = state
        value = (value ^ (value >> 15)) &* (value | 1)
        value ^= value &+ ((value ^ (value >> 7)) &* (value | 61))
        return CGFloat(value ^ (value >> 14)) / 4_294_967_296
    }

    mutating func between(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        low + (high - low) * next()
    }
}

extension UIColor {
    fileprivate nonisolated convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1,
        )
    }
}
