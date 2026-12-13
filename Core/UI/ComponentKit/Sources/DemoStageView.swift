import PinLayout
public import UIKit

// MARK: - DemoStageView

/// A screen of the app played by a finger that isn't there: the real views, filled with demo values, on an iPhone-wide
/// stage scaled into whatever room it's given. The script loops while the stage is in a window and the app is active,
/// and starts over from `reset` after a pause. With Reduce Motion the finger stays hidden and the script crossfades
/// between its key states instead.
public final class DemoStageView: UIView {

    // MARK: Static Properties

    /// The stage is laid out this wide, as an iPhone is, then scaled.
    public static let screenWidth: CGFloat = 402

    // MARK: Computed Properties

    public var reducesMotion: Bool {
        UIAccessibility.isReduceMotionEnabled
    }

    /// The stage's own size, in its points, before scaling.
    public var screenSize: CGSize {
        screen.bounds.size
    }

    // MARK: Properties

    /// Where the scene's views go, laid out at `screenSize`.
    public let screen = UIView()
    /// Puts the scene back as it starts, before every loop.
    public var reset: (() -> Void)?
    /// One loop of the scene; cancelled when the stage leaves the window.
    public var script: ((DemoStageView) async throws -> Void)?
    /// The scene lays out its views at the stage's size.
    public var layout: ((CGSize) -> Void)?

    private let finger = DemoFingerView()
    private var playing: Task<Void, Never>?
    private var observers = [any NSObjectProtocol]()

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        super.init(frame: frame)

        clipsToBounds = true
        screen.clipsToBounds = true
        screen.isUserInteractionEnabled = false
        finger.alpha = 0
        addSubview(screen)
        screen.addSubview(finger)
        screen.traitOverrides.horizontalSizeClass = .compact
        screen.traitOverrides.verticalSizeClass = .regular
        let center = NotificationCenter.default
        observers = [
            center
                .addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.stop() }
                },
            center
                .addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.startIfVisible() }
                },
            center.addObserver(
                forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
                object: nil,
                queue: .main,
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.stop()
                    self?.startIfVisible()
                }
            },
        ]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        playing?.cancel()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        let scale = bounds.width / Self.screenWidth
        guard scale > 0 else {
            return
        }
        let size = CGSize(width: Self.screenWidth, height: (bounds.height / scale).rounded())
        screen.transform = .identity
        if screen.bounds.size != size {
            screen.bounds = CGRect(origin: .zero, size: size)
            layout?(size)
        }
        screen.transform = CGAffineTransform(scaleX: scale, y: scale)
        screen.center = CGPoint(x: bounds.midX, y: bounds.midY)
        screen.bringSubviewToFront(finger)
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()

        if window == nil {
            stop()
        } else {
            startIfVisible()
        }
    }

    // MARK: Static Functions

    private static func interpolate(_ from: CGPoint, _ to: CGPoint, _ progress: CGFloat) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
    }

    private static func easeInOut(_ t: CGFloat) -> CGFloat {
        t * t * (3 - 2 * t)
    }

    // MARK: Functions

    public func wait(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    /// Runs `step` on every frame for `duration` with the eased progress, 0 to 1.
    public func animate(duration: Double, step: @escaping (CGFloat) -> Void) async throws {
        try await DemoFrameClock.run(duration: duration) { progress in
            step(Self.easeInOut(progress))
        }
    }

    /// The finger comes down at `point` (in the stage's points).
    public func showFinger(at point: CGPoint) async throws {
        guard !reducesMotion else {
            return
        }
        finger.center = point
        finger.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
        UIView.animate(springDuration: 0.3, bounce: 0) {
            self.finger.alpha = 1
            self.finger.transform = .identity
        }
        try await wait(0.3)
    }

    public func hideFinger() async throws {
        guard !reducesMotion else {
            return
        }
        UIView.animate(springDuration: 0.3, bounce: 0) {
            self.finger.alpha = 0
            self.finger.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
        }
        try await wait(0.3)
    }

    /// Glides the finger to `point` above the glass.
    public func moveFinger(to point: CGPoint, duration: Double = 0.6) async throws {
        guard !reducesMotion else {
            return
        }
        let start = finger.center
        try await animate(duration: duration) { [finger] progress in
            finger.center = Self.interpolate(start, point, progress)
        }
    }

    /// Moves to `point` if it isn't there, then taps; `action` runs as the finger lifts, where a touch-up would act.
    public func tap(at point: CGPoint, action: () -> Void = { }) async throws {
        guard !reducesMotion else {
            action()
            return
        }
        if finger.alpha == 0 {
            try await showFinger(at: point)
        } else if finger.center != point {
            try await moveFinger(to: point)
        }
        finger.press(true)
        try await wait(0.14)
        finger.press(false)
        action()
        try await wait(0.18)
    }

    /// Presses at `from`, drags to `to` calling `step` with the eased progress each frame, then lifts.
    public func drag(from: CGPoint,
                     to: CGPoint,
                     duration: Double,
                     step: @escaping (CGFloat) -> Void) async throws {
        guard !reducesMotion else {
            step(1)
            return
        }
        if finger.alpha == 0 {
            try await showFinger(at: from)
        } else if finger.center != from {
            try await moveFinger(to: from)
        }
        finger.press(true)
        try await wait(0.12)
        try await animate(duration: duration) { [finger] progress in
            finger.center = Self.interpolate(from, to, progress)
            step(progress)
        }
        finger.press(false)
        try await wait(0.1)
    }

    /// A change shown at once in a crossfade: how a scene moves between key states with Reduce Motion.
    public func crossfade(_ change: @escaping () -> Void) async throws {
        fade(change)
        try await wait(0.45)
    }

    /// `crossfade(_:)` without waiting for it, for a finger's action.
    public func fade(_ change: @escaping () -> Void) {
        UIView.transition(with: screen, duration: 0.45, options: [.transitionCrossDissolve, .allowAnimatedContent]) {
            UIView.performWithoutAnimation(change)
        }
    }

    private func startIfVisible() {
        guard playing == nil, window != nil, UIApplication.shared.applicationState != .background, let script else {
            return
        }
        playing = Task { [weak self] in
            while !Task.isCancelled, let self {
                finger.alpha = 0
                reset?()
                do {
                    try await script(self)
                } catch {
                    return
                }
            }
        }
    }

    private func stop() {
        playing?.cancel()
        playing = nil
        finger.alpha = 0
        finger.press(false)
    }
}

// MARK: - DemoFingerView

/// The touch the stage shows: a soft disc that reads on light and dark screens and on photos.
private final class DemoFingerView: UIView {

    // MARK: Static Properties

    private static let side: CGFloat = 52

    // MARK: Lifecycle

    override init(frame _: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))

        isUserInteractionEnabled = false
        layer.cornerRadius = Self.side / 2
        backgroundColor = UIColor.white.withAlphaComponent(0.55)
        layer.borderColor = UIColor.black.withAlphaComponent(0.18).cgColor
        layer.borderWidth = 1.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Functions

    func press(_ pressed: Bool) {
        UIView.animate(springDuration: pressed ? 0.12 : 0.25, bounce: 0) {
            self.transform = pressed ? CGAffineTransform(scaleX: 0.82, y: 0.82) : .identity
            self.backgroundColor = UIColor.white.withAlphaComponent(pressed ? 0.8 : 0.55)
        }
    }
}

// MARK: - DemoFrameClock

/// Frames from the display, so a finger and what it drags move together, frame for frame.
@MainActor
private final class DemoFrameClock: NSObject {

    // MARK: Properties

    private let duration: Double
    private let step: (CGFloat) -> Void
    private var start: CFTimeInterval?
    private var link: CADisplayLink?
    private var continuation: CheckedContinuation<Void, any Error>?

    // MARK: Lifecycle

    private init(duration: Double, step: @escaping (CGFloat) -> Void) {
        self.duration = duration
        self.step = step
    }

    // MARK: Static Functions

    static func run(duration: Double, step: @escaping (CGFloat) -> Void) async throws {
        let clock = DemoFrameClock(duration: duration, step: step)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                clock.begin(continuation)
            }
        } onCancel: {
            Task { @MainActor in clock.finish(throwing: CancellationError()) }
        }
    }

    // MARK: Functions

    private func begin(_ continuation: CheckedContinuation<Void, any Error>) {
        guard !Task.isCancelled else {
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc
    private func tick(_ link: CADisplayLink) {
        let start = start ?? link.timestamp
        self.start = start
        let progress = duration > 0 ? min(1, (link.targetTimestamp - start) / duration) : 1
        step(CGFloat(progress))
        if progress >= 1 {
            finish(throwing: nil)
        }
    }

    private func finish(throwing error: any Error?) {
        link?.invalidate()
        link = nil
        guard let continuation else {
            return
        }
        self.continuation = nil
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}
