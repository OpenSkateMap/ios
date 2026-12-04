import PinLayout
public import UIKit

/// iPad holds a screen's content to the readable width (UIKit's `readableContentGuide`) by moving it in by the same
/// gutter on both sides, so everything keeps its margins relative to each other; iPhone keeps its own margins, in
/// landscape too.
extension UIView {

    // MARK: Computed Properties

    /// On iPad, how far past the layout margins the readable width begins on each side; zero on iPhone.
    public var readableGutter: CGFloat {
        guard traitCollection.userInterfaceIdiom == .pad else {
            return 0
        }
        return max(0, pin.readableMargins.left - layoutMargins.left, pin.readableMargins.right - layoutMargins.right)
    }

    // MARK: Functions

    /// `insets` moved in by `readableGutter` on both sides.
    public func readableInsets(_ insets: UIEdgeInsets) -> UIEdgeInsets {
        let gutter = readableGutter
        return UIEdgeInsets(top: insets.top, left: insets.left + gutter, bottom: insets.bottom, right: insets.right + gutter)
    }
}

extension UICollectionViewCompositionalLayout {

    // MARK: Static Functions

    /// A compositional layout whose sections move in by its collection view's `readableGutter` on both sides.
    public static func readable(configuration: UICollectionViewCompositionalLayoutConfiguration =
        UICollectionViewCompositionalLayoutConfiguration(
        ),
        sectionProvider: @escaping UICollectionViewCompositionalLayoutSectionProvider)
        -> UICollectionViewCompositionalLayout {
        weak var layout: UICollectionViewCompositionalLayout?
        let readable = UICollectionViewCompositionalLayout(sectionProvider: { index, environment in
            guard let section = sectionProvider(index, environment) else {
                return nil
            }
            let gutter = layout?.collectionView?.readableGutter ?? 0
            section.contentInsets.leading += gutter
            section.contentInsets.trailing += gutter
            return section
        }, configuration: configuration)
        layout = readable
        return readable
    }

    /// `list(using:)` within the readable width on iPad.
    public static func readableList(using configuration: UICollectionLayoutListConfiguration)
        -> UICollectionViewCompositionalLayout {
        readable { _, environment in
            NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }
    }
}
