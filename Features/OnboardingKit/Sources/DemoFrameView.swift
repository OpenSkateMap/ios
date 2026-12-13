import PinLayout
import UIKit

/// A step's demo in a phone's outline, as tall as the step leaves room for and a phone's proportions at most: one
/// VoiceOver element that says what it shows, so it never takes focus from the buttons.
final class DemoFrameView: UIView {

    // MARK: Static Properties

    /// Below this the demo scrolls with the page instead of shrinking (large text sizes).
    static let minimumHeight: CGFloat = 320

    private static let bezel: CGFloat = 5
    /// SOURCE: an iPhone 17 Pro's screen, 402 × 874 pt, and its corner radius of about 55 pt.
    private static let phoneAspect: CGFloat = 402 / 874
    private static let phoneCornerRatio: CGFloat = 55 / 402
    /// Wider than a phone shortens what the demo shows of it; past this it stops getting wider.
    private static let widestAspect: CGFloat = 0.68
    private static let widest: CGFloat = 402

    // MARK: Properties

    private let device = UIView()
    private let demo: UIView?

    // MARK: Lifecycle

    init(demo: UIView?, label: String) {
        self.demo = demo
        super.init(frame: .zero)

        device.layer.cornerCurve = .continuous
        device.layer.borderWidth = Self.bezel
        device.clipsToBounds = true
        device.backgroundColor = .secondarySystemBackground
        if let demo {
            device.addSubview(demo)
        }
        addSubview(device)
        isAccessibilityElement = true
        accessibilityLabel = label
        accessibilityTraits = .image
        drawBezel()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in
            view.drawBezel()
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        let width = min(bounds.width, bounds.height * Self.widestAspect, Self.widest)
        let height = min(bounds.height, width / Self.phoneAspect)
        device.pin
            .top()
            .hCenter()
            .width(width)
            .height(height)
        device.layer.cornerRadius = width * Self.phoneCornerRatio
        demo?.pin
            .all(Self.bezel)
        demo?.layer.cornerRadius = device.layer.cornerRadius - Self.bezel
        demo?.layer.cornerCurve = .continuous
        demo?.clipsToBounds = true
    }

    // MARK: Functions

    private func drawBezel() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        device.layer.borderColor = (isDark ? UIColor.systemGray4 : UIColor.label).resolvedColor(with: traitCollection).cgColor
    }
}
