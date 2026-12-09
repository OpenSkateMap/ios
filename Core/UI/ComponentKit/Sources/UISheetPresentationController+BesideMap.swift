public import UIKit

extension UISheetPresentationController {
    /// On the leading edge in a wide window, beside the map; full width when narrow. A form sheet (iPad's centred card)
    /// keeps its own placement.
    public func placeBesideMap() {
        guard presentedViewController.modalPresentationStyle != .formSheet else {
            return
        }
        prefersEdgeAttachedInCompactHeight = true
        prefersPageSizing = false
        widthFollowsPreferredContentSizeWhenEdgeAttached = true
        if #available(iOS 27, *) {
            preferredPlacement = .leading
        }
    }
}
