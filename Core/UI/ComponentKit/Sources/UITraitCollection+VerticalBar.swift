public import UIKit

extension UITraitCollection {

    public var prefersVerticalBar: Bool {
        if #available(iOS 27.1, *) {
            return verticalBarEdge != .unspecified
        }
        return false
    }
}
