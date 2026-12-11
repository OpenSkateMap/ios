public import UIKit

extension UIViewController {
    /// A form sheet's height in a regular-width window, at the width UIKit chose for it.
    /// WORKAROUND: A form sheet sizes by `preferredContentSize` and ignores its detents; a zero width there drops the
    /// whole size, so the width is the one the sheet was first laid out at. UIKit caps the height to the window.
    public func setFormSheetHeight(_ height: CGFloat) {
        let width = preferredContentSize.width > 0 ? preferredContentSize.width : view.bounds.width
        guard width > 0 else {
            return
        }
        let size = CGSize(width: width, height: height)
        if preferredContentSize != size {
            preferredContentSize = size
        }
    }
}
