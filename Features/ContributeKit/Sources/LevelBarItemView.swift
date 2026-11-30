import ComponentKit
import PinLayout
import SwiftUI
import UIKit

// MARK: - LevelBarItemView

/// The level in Contribute's navigation bar, the custom view of its trailing glass item: `LevelBadge` with the whole
/// item one button. A change shown on screen animates; a level-up sweeps the ring through the full turn into the next
/// level while the number rolls over.
final class LevelBarItemView: UIControl {

    // MARK: Static Properties

    /// Room around the badge inside the item's glass, so the target is the bar's 44 pt.
    private static let side: CGFloat = 36
    private static let pressedScale: CGFloat = 0.9

    // MARK: Overridden Properties

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.side, height: Self.side)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else {
                return
            }
            let pressed = isHighlighted && !UIAccessibility.isReduceMotionEnabled
            UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                self.host.view.transform = pressed
                    ? CGAffineTransform(scaleX: Self.pressedScale, y: Self.pressedScale)
                    : .identity
                self.host.view.alpha = self.isHighlighted && UIAccessibility.isReduceMotionEnabled ? 0.6 : 1
            }
        }
    }

    // MARK: Properties

    private(set) var level: StatsSummary.Level

    private let badgeState: LevelBadgeState
    private let host: UIHostingController<LevelBadge>

    // MARK: Lifecycle

    init(level: StatsSummary.Level) {
        self.level = level
        badgeState = LevelBadgeState(number: level.number, position: Self.position(of: level))
        host = UIHostingController(rootView: LevelBadge(state: badgeState))
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))

        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false
        addSubview(host.view)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = ContributeKitStrings.Contribute.Stats.A11y.hint
        showsLargeContentViewer = true
        addInteraction(UILargeContentViewerInteraction())
        addAction(UIAction { [weak self] _ in self?.sendActions(for: .primaryActionTriggered) }, for: .touchUpInside)
        describe(level)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        host.view.pin
            .center()
            .size(LevelBadge.side)
    }

    override func sizeThatFits(_: CGSize) -> CGSize {
        intrinsicContentSize
    }

    // MARK: Static Functions

    /// Never a whole turn short of the next level: a full ring is the moment it's reached.
    private static func position(of level: StatsSummary.Level) -> Double {
        Double(level.number) + min(level.progress, 0.999)
    }

    // MARK: Functions

    func show(_ level: StatsSummary.Level, animated: Bool) {
        guard level != self.level else {
            return
        }
        let levelUp = level.number > self.level.number
        self.level = level
        describe(level)
        guard animated else {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                badgeState.number = level.number
                badgeState.position = Self.position(of: level)
            }
            return
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            withAnimation(.easeInOut(duration: 0.3)) {
                badgeState.number = level.number
                badgeState.position = Self.position(of: level)
                badgeState.revision += 1
            }
            return
        }
        // Rare and earned, so slower than a control's feedback: the sweep lands on a strong ease-out.
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: levelUp ? 1.1 : 0.6)) {
            badgeState.position = Self.position(of: level)
        }
        withAnimation(.spring(duration: 0.4, bounce: 0.2).delay(levelUp ? 0.15 : 0)) {
            badgeState.number = level.number
            if levelUp {
                badgeState.levelUps += 1
            }
        }
    }

    private func describe(_ level: StatsSummary.Level) {
        let title = ContributeKitStrings.Contribute.Stats.level(level.number)
        accessibilityLabel = title
        accessibilityValue = ContributeKitStrings.Contribute.Stats.toNextLevel(level.toNext, level.number + 1)
        largeContentTitle = title
    }
}
