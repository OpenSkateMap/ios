import PinLayout
import UIKit

/// The agents Your Agent works with, as their app icons overlapping like a stack of avatars: one VoiceOver element that
/// names them.
final class AgentStackView: UIView {

    // MARK: Static Properties

    private static let side: CGFloat = 52
    /// The background's ring around each icon, which cuts it out of the one behind.
    private static let ring: CGFloat = 3
    private static let overlap: CGFloat = 14

    // MARK: Properties

    private let agents: [(name: String, icon: UIImage)] = [
        ("Claude", OnboardingKitAsset.claudeIcon.image),
        ("ChatGPT", OnboardingKitAsset.chatgptIcon.image),
        ("Grok", OnboardingKitAsset.grokIcon.image),
    ]
    private lazy var tiles = agents.map { _ in UIImageView() }
    private lazy var rings = agents.map { _ in UIView() }

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        for (ring, tile) in zip(rings, tiles).reversed() {
            ring.backgroundColor = .systemBackground
            ring.layer.cornerCurve = .continuous
            tile.layer.cornerCurve = .continuous
            tile.layer.cornerRadius = Self.side * 0.2237
            tile.layer.borderWidth = 1
            tile.clipsToBounds = true
            ring.addSubview(tile)
            addSubview(ring)
        }
        isAccessibilityElement = true
        accessibilityLabel = ListFormatter.localizedString(byJoining: agents.map(\.name))
        accessibilityTraits = .image
        drawTiles()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (view: Self, _) in
            view.drawTiles()
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        let outer = Self.side + Self.ring * 2
        for (index, ring) in rings.enumerated() {
            ring.pin
                .top()
                .start(CGFloat(index) * (outer - Self.overlap))
                .size(outer)
            ring.layer.cornerRadius = outer * 0.2237
        }
        for tile in tiles {
            tile.pin
                .all(Self.ring)
        }
    }

    override func sizeThatFits(_: CGSize) -> CGSize {
        let outer = Self.side + Self.ring * 2
        let count = CGFloat(agents.count)
        return CGSize(width: count * outer - (count - 1) * Self.overlap, height: outer)
    }

    // MARK: Functions

    /// An edge on every icon, so a white or black one still reads against the page in either appearance.
    private func drawTiles() {
        for (tile, agent) in zip(tiles, agents) {
            tile.image = agent.icon
            tile.layer.borderColor = UIColor.opaqueSeparator.resolvedColor(with: traitCollection).cgColor
        }
    }
}
