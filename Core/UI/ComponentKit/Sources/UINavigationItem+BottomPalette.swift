import ObjectiveC
import SwiftMacros
public import UIKit

/// A view under the navigation bar's title across its full width, part of the bar: the list scrolls under it, it
/// compacts as the list scrolls and moves with pushes. UIKit private API (iOS 26 and 27); each call's type encoding is
/// checked first, and on a mismatch it returns false and the caller shows the view its own way.
extension UINavigationItem {

    // MARK: Static Properties

    private static let paletteClassName = #Obfuscate("_UINavigationBarPalette")
    private static let allocName = #Obfuscate("alloc")
    private static let initName = #Obfuscate("initWithContentView:")
    private static let setHeightName = #Obfuscate("setPreferredHeight:")
    private static let setPaletteName = #Obfuscate("_setBottomPalette:")

    // MARK: Functions

    /// Shows `contentView` under the bar at `height`, or removes the palette when nil.
    @discardableResult
    public func setBottomPalette(_ contentView: UIView?, height: CGFloat) -> Bool {
        let setPalette = NSSelectorFromString(Self.setPaletteName)
        guard Self.encoding(of: setPalette, in: UINavigationItem.self) == "v24@0:8@16" else {
            return false
        }
        guard let contentView else {
            _ = perform(setPalette, with: nil)
            return true
        }
        let create = NSSelectorFromString(Self.initName)
        let setHeight = NSSelectorFromString(Self.setHeightName)
        guard let paletteClass = NSClassFromString(Self.paletteClassName),
              Self.encoding(of: create, in: paletteClass) == "@24@0:8@16",
              let heightMethod = class_getInstanceMethod(paletteClass, setHeight),
              method_getTypeEncoding(heightMethod).map({ String(cString: $0) }) == "v24@0:8d16" else {
            return false
        }
        typealias SetHeight = @convention(c) (AnyObject, Selector, CGFloat) -> Void
        let applyHeight = unsafeBitCast(method_getImplementation(heightMethod), to: SetHeight.self)
        guard let allocated = (paletteClass as AnyObject).perform(NSSelectorFromString(Self.allocName))?.takeUnretainedValue(),
              // SAFETY: `init` consumes the allocation and returns its own +1.
              let palette = allocated.perform(create, with: contentView)?.takeRetainedValue() else {
            return false
        }
        applyHeight(palette, setHeight, height)
        _ = perform(setPalette, with: palette)
        return true
    }

    private static func encoding(of selector: Selector, in type: AnyClass) -> String? {
        class_getInstanceMethod(type, selector).flatMap(method_getTypeEncoding).map { String(cString: $0) }
    }
}
