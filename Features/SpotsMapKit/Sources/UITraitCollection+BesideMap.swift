import UIKit

extension UITraitCollection {

    var placesCardBesideMap: Bool {
        horizontalSizeClass == .regular || verticalSizeClass == .compact
    }
}

extension UIView {
    var discoverMargins: UIEdgeInsets {
        // INVARIANT: Beside the map the card itself already clears the safe area.
        let safe = traitCollection.placesCardBesideMap ? .zero : safeAreaInsets
        return UIEdgeInsets(top: 0, left: 16 + safe.left, bottom: 0, right: 16 + safe.right)
    }

    var discoverRowInsets: NSDirectionalEdgeInsets {
        let sides = discoverMargins
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        return NSDirectionalEdgeInsets(
            top: 0,
            leading: rtl ? sides.right : sides.left,
            bottom: 0,
            trailing: rtl ? sides.left : sides.right,
        )
    }
}
