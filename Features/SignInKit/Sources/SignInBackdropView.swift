import ComponentKit
import PinLayout
import UIKit

final class SignInBackdropView: UIView {

    // MARK: Computed Properties

    var hasFootage: Bool {
        footage != nil
    }

    // MARK: Properties

    var isPlaying = false {
        didSet {
            if isPlaying != oldValue {
                videoView?.isPlaying = isPlaying
                grainView?.isAnimating = isPlaying
            }
        }
    }

    var textTop: CGFloat = 0 {
        didSet {
            if textTop != oldValue {
                setNeedsLayout()
            }
        }
    }

    private let footage: SignInFootage?
    private let grainView: FilmGrainView?
    private var cut: SignInFootage.Cut?
    private var videoView: LoopingVideoView?
    private let topScrimLayer = CAGradientLayer()
    private let bottomScrimLayer = CAGradientLayer()

    // MARK: Lifecycle

    init(footage: SignInFootage?) {
        self.footage = footage
        grainView = footage.map { _ in FilmGrainView() }
        super.init(frame: .zero)

        backgroundColor = .black
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true

        topScrimLayer.colors = [0.62, 0.48, 0.26, 0.08, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
        bottomScrimLayer.colors = [0, 0.06, 0.2, 0.42, 0.62, 0.76, 0.84].map {
            UIColor.black.withAlphaComponent($0).cgColor
        }

        if let grainView {
            addSubview(grainView)
        }
        layer.addSublayer(topScrimLayer)
        layer.addSublayer(bottomScrimLayer)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        showCut()
        videoView?.pin
            .all()
        grainView?.pin
            .all()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        topScrimLayer.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(230, bounds.height / 3.5))
        let scrimTop = max(0, textTop - 120)
        bottomScrimLayer.frame = CGRect(x: 0, y: scrimTop, width: bounds.width, height: bounds.height - scrimTop)
        CATransaction.commit()
    }

    // MARK: Functions

    /// Swaps in the cut nearest the view's shape, so an iPad keeps a sharp one as it rotates or resizes.
    private func showCut() {
        guard let footage else {
            return
        }
        let next = footage.cut(filling: bounds.size, idiom: traitCollection.userInterfaceIdiom)
        guard next != cut else {
            return
        }
        cut = next
        videoView?.removeFromSuperview()
        let video = LoopingVideoView(url: next.video, poster: next.poster)
        video.isPlaying = isPlaying
        insertSubview(video, at: 0)
        videoView = video
    }
}
