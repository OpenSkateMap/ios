import ComponentKit
import ImageKit
import PinLayout
public import SpotModelKit
public import UIKit

// MARK: - SpotPageDemoView

/// The spot sheet's page for a spot that isn't in the database, under the sheet's tint: what the introduction's map demo
/// opens. Nothing on it acts, loads details or reads the person's data.
public final class SpotPageDemoView: UIView {

    // MARK: Properties

    private let tint = CAGradientLayer()
    private let pageView = SpotPageView()
    private let base: UIColor

    // MARK: Lifecycle

    public init(spot: SpotIndex, detail: SpotDetail, city: City) {
        base = spot.coverThumbhash.flatMap { ThumbHashRenderer.averageColor(base64: $0) } ?? spot.kind.tint
        super.init(frame: .zero)

        backgroundColor = .systemBackground
        layer.addSublayer(tint)
        pageView.isStarred = false
        pageView.show(SpotPage(spot: spot, detail: detail, city: city), address: city.localizedName)
        pageView.cover.isOnScreen = false
        addSubview(pageView)
        applyTint()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in
            view.applyTint()
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tint.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 480)
        CATransaction.commit()
        pageView.summaryHeight = SpotSheetViewController.smallDetentHeight
        pageView.pin
            .top()
            .start()
            .width(bounds.width)
            .height(pageView.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height)
    }

    // MARK: Functions

    private func applyTint() {
        let base = base.resolvedColor(with: traitCollection)
        let background = UIColor.systemBackground.resolvedColor(with: traitCollection)
        tint.colors = [base.withAlphaComponent(0.35).cgColor, background.withAlphaComponent(0).cgColor]
    }
}
