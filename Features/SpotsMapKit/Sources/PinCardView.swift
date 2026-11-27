import ComponentKit
import ImageKit
import PinLayout
import SpotModelKit
import UIKit

final class PinCardView: UIView {

    // MARK: Properties

    var isSelected = false {
        didSet {
            guard isSelected != oldValue else {
                return
            }
            frameView.image = PinArt.frame(selected: isSelected, scale: traitCollection.displayScale)
        }
    }

    private let frameView = UIImageView()
    private let photoView = UIImageView()
    private let artView = SpotArtView()
    private var shown: (id: String, key: String?, thumbhash: String?, kind: SpotKind)?
    private let loader = PhotoLoader()

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        isUserInteractionEnabled = false
        photoView.contentMode = .scaleAspectFill
        photoView.clipsToBounds = true
        photoView.layer.cornerRadius = PinArt.cornerRadius - PinArt.border
        photoView.layer.cornerCurve = .continuous
        photoView.addSubview(artView)
        for subview in [frameView, photoView] {
            addSubview(subview)
        }
        frameView.image = PinArt.frame(selected: false, scale: traitCollection.displayScale)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        frameView.pin
            .all(-PinArt.shadowInset)
        photoView.pin
            .all(PinArt.border)
        artView.pin
            .all()
    }

    // MARK: Functions

    func show(_ spot: SpotIndex) {
        if let shown, shown.id == spot.id, shown.key == spot.coverKey, shown.thumbhash == spot.coverThumbhash,
           shown.kind == spot.kind {
            return
        }
        reset()
        shown = (spot.id, spot.coverKey, spot.coverThumbhash, spot.kind)
        photoView.backgroundColor = spot.kind.tint
        guard spot.coverKey != nil || spot.coverThumbhash != nil else {
            artView.show(spot.kind, id: spot.id)
            artView.isHidden = false
            return
        }
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        loader.show(key: spot.coverKey, thumbhash: spot.coverThumbhash, size: .pin, scale: scale, in: photoView)
    }

    func reset() {
        loader.cancel()
        shown = nil
        photoView.image = nil
        artView.isHidden = true
    }
}
