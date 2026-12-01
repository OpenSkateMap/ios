import ObjectiveC
import SwiftMacros
public import UIKit

extension UIImage {
    /// An installed app's own icon as the system draws it for `traitCollection`'s appearance, `side` points wide (the
    /// settings-icon size by default), to stand for that app in a row about it. Nothing when this system can't hand it
    /// over: the caller shows its own tile then.
    public static func appIcon(bundleIdentifier: String,
                               side: CGFloat? = nil,
                               traitCollection: UITraitCollection = .current) -> UIImage? {
        guard let source = AppIconSource.available else {
            return nil
        }
        let format = UIGraphicsImageRendererFormat(for: traitCollection)
        var icon: UIImage?
        // The lookup reads the appearance from the current traits.
        traitCollection.performAsCurrent {
            icon = source.icon(bundleIdentifier, scale: format.scale)
        }
        guard let icon else {
            return nil
        }
        let side = side ?? defaultTileSide(for: traitCollection)
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            icon.draw(in: bounds)
            // A hairline, as Settings draws around its icons: a white icon has no edge on a white row without it.
            let line = 1 / format.scale
            let edge = UIBezierPath(roundedRect: bounds.insetBy(dx: line / 2, dy: line / 2), cornerRadius: side * 0.2237)
            edge.lineWidth = line
            UIColor.separator.resolvedColor(with: traitCollection).setStroke()
            edge.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }
}

// MARK: - AppIconSource

/// UIKit's private icon lookup, found once; nil when this system doesn't have it as expected.
private struct AppIconSource {

    // MARK: Types

    typealias Make = @convention(c) (AnyClass, Selector, NSString, Int32, CGFloat) -> UIImage?

    // MARK: Static Properties

    static let available = AppIconSource()

    /// The Home Screen's 60 pt icon, in the system's shape: the one format that draws every app the same way.
    private static let homeScreenFormat: Int32 = 2

    // MARK: Properties

    private let selector: Selector
    private let make: Make

    // MARK: Lifecycle

    private init?() {
        let selector = NSSelectorFromString(#Obfuscate("_applicationIconImageForBundleIdentifier:format:scale:"))
        // `+ (UIImage *)…:(NSString *) format:(int) scale:(CGFloat)`, as of iOS 27.
        guard let method = class_getClassMethod(UIImage.self, selector),
              method_getTypeEncoding(method).map({ String(cString: $0) }) == "@36@0:8@16i24d28" else {
            return nil
        }
        self.selector = selector
        make = unsafeBitCast(method_getImplementation(method), to: Make.self)
    }

    // MARK: Functions

    func icon(_ bundleIdentifier: String, scale: CGFloat) -> UIImage? {
        make(UIImage.self, selector, bundleIdentifier as NSString, Self.homeScreenFormat, scale)
    }
}
