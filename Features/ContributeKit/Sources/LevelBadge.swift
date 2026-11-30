import ComponentKit
import Observation
import SwiftUI

// MARK: - LevelBadgeState

/// What the badge draws, changed by `LevelBarItemView`.
@MainActor
@Observable
final class LevelBadgeState {

    // MARK: Properties

    var number: Int
    /// The level plus how far into it, so one animation sweeps a level-up through the full ring and on into the next.
    var position: Double
    /// Moves with each change Reduce Motion shows, which crossfades the whole badge instead.
    var revision = 0
    /// Moves with each animated level-up, which pops the badge once.
    var levelUps = 0

    // MARK: Lifecycle

    init(number: Int, position: Double) {
        self.number = number
        self.position = position
    }
}

// MARK: - LevelBadge

/// The level in heavy compressed type inside a thin ring in the brand orange, filled as far as the level is done.
struct LevelBadge: View {

    // MARK: Static Properties

    static let side: CGFloat = 30

    private static let lineWidth: CGFloat = 2.5

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: Properties

    let state: LevelBadgeState

    // MARK: Content Properties

    var body: some View {
        ZStack {
            face
                .id(reduceMotion ? state.revision : 0)
                .transition(.opacity)
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
    }

    private var face: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: Self.lineWidth)
            LevelRing(position: state.position)
                .stroke(Color(uiColor: .brand), style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
            Text(state.number, format: .number)
                .font(.system(size: 16, weight: .heavy).width(.compressed))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 5)
                .contentTransition(.numericText(value: Double(state.number)))
        }
        .padding(Self.lineWidth / 2)
        .phaseAnimator([1, 1.14, 1], trigger: state.levelUps) { content, scale in
            content.scaleEffect(scale)
        } animation: { _ in
            .spring(duration: 0.35, bounce: 0.35)
        }
    }
}

// MARK: - LevelRing

/// The arc for the part of the level that's done, from the top, clockwise; whole levels are full turns.
private nonisolated struct LevelRing: Shape {

    // MARK: Animatable Properties

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    // MARK: Properties

    var position: Double

    // MARK: Functions

    func path(in rect: CGRect) -> Path {
        let done = position - position.rounded(.down)
        guard done > 0.001 else {
            return Path()
        }
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: min(rect.width, rect.height) / 2,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * done),
            clockwise: false,
        )
        return path
    }
}
