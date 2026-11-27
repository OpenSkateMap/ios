import ComponentKit
import PinLayout
import UIKit

/// "You're at Southbank Undercroft. Still skateable?" at the top of Contribute while the person is at a spot.
final class SpotCheckCell: ContributeCardCell {

    // MARK: Properties

    let checkView = SpotCheckView()

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        card.addSubview(checkView)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutContent(width: CGFloat) -> CGFloat {
        let height = checkView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        checkView.pin
            .top(Self.padding)
            .start(Self.padding)
            .width(width)
            .height(height)
        return height
    }
}
