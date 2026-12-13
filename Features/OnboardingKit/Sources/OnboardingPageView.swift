import ComponentKit
import PinLayout
import UIKit

// MARK: - OnboardingPageView

/// A step of the introduction: a large rounded title, an optional line under it, the step's items one under another,
/// and its buttons at the bottom. The items fade in one after another, each rising a little, once the page has slid in.
final class OnboardingPageView: UIView {

    // MARK: Static Properties

    static let margin: CGFloat = 24

    /// SOURCE: the introduction's measured stagger: the first item after the slide, then one every 140 ms.
    private static let firstItemDelay = 0.35
    private static let itemInterval = 0.14
    private static let rise: CGFloat = 8

    // MARK: Properties

    let primaryButton = UIButton(configuration: .primaryCapsule(title: ""))
    let secondaryButton = UIButton(configuration: .plain())

    private let scrollView = UIScrollView().softEdges()
    private let titleLabel = Label()
    private let subtitleLabel = Label()
    private let header: UIView?
    private var items = [UIView]()
    private var itemsTop: CGFloat = 40
    private var itemSpacing: CGFloat = 28
    private var shownCount = 0
    private var staggering: Task<Void, Never>?

    // MARK: Lifecycle

    /// `header` sits over the title, such as the agents a step is about.
    init(title: String, subtitle: String?, header: UIView? = nil) {
        self.header = header
        super.init(frame: .zero)

        scrollView.alwaysBounceVertical = false
        scrollView.contentInsetAdjustmentBehavior = .never
        addSubview(scrollView)

        titleLabel.text = title
        titleLabel.font = .preferredFont(forTextStyle: .largeTitle, weight: .bold, design: .rounded)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits = .header
        scrollView.addSubview(titleLabel)
        if let header {
            header.alpha = 0
            scrollView.addSubview(header)
        }

        subtitleLabel.text = subtitle
        subtitleLabel.font = .preferredFont(forTextStyle: .body)
        subtitleLabel.adjustsFontForContentSizeCategory = true
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0
        subtitleLabel.isHidden = subtitle == nil
        scrollView.addSubview(subtitleLabel)

        secondaryButton.configuration?.baseForegroundColor = .secondaryLabel
        secondaryButton.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .preferredFont(forTextStyle: .body, weight: .medium)
            return attributes
        }
        secondaryButton.isHidden = true
        addSubview(primaryButton)
        addSubview(secondaryButton)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        staggering?.cancel()
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        let insets = readableInsets(UIEdgeInsets(
            top: 0,
            left: safeAreaInsets.left + Self.margin,
            bottom: 0,
            right: safeAreaInsets.right + Self.margin,
        ))
        let width = bounds.width - insets.left - insets.right
        let buttonHeight = primaryButton.capsuleHeight(fitting: width)
        let secondaryHeight: CGFloat = secondaryButton.isHidden ? 0 : 44
        secondaryButton.pin
            .bottom(safeAreaInsets.bottom + 4)
            .horizontally(insets)
            .height(secondaryHeight)
        primaryButton.pin
            .above(of: secondaryButton)
            .horizontally(insets)
            .height(buttonHeight)
            .marginBottom(secondaryButton.isHidden ? 8 : 4)
        scrollView.pin
            .top()
            .horizontally()
            .above(of: primaryButton)
            .marginBottom(12)

        var titleTop: CGFloat = 8
        if let header {
            let size = header.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            header.pin
                .top(12)
                .start(insets)
                .size(size)
            titleTop = header.frame.maxY + 20
        }
        titleLabel.pin
            .top(titleTop)
            .horizontally(insets)
            .sizeToFit(.width)
        subtitleLabel.pin
            .below(of: titleLabel)
            .horizontally(insets)
            .marginTop(8)
            .sizeToFit(.width)
        var bottom = subtitleLabel.isHidden ? titleLabel.frame.maxY : subtitleLabel.frame.maxY
        for (index, item) in items.enumerated() {
            let top = bottom + (index == 0 ? itemsTop : itemSpacing)
            let height = item is DemoFrameView
                ? max(DemoFrameView.minimumHeight, scrollView.bounds.height - top - 16)
                : item.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            item.pin
                .top(top)
                .horizontally(insets)
                .height(height)
            bottom = item.frame.maxY
        }
        scrollView.contentSize = CGSize(width: bounds.width, height: bottom + 16)
    }

    // MARK: Functions

    func setPrimary(_ title: String, isBusy: Bool = false) {
        primaryButton.configuration?.title = title
        primaryButton.configuration?.showsActivityIndicator = isBusy
        primaryButton.isEnabled = !isBusy
        setNeedsLayout()
    }

    func setSecondary(_ title: String?) {
        secondaryButton.configuration?.title = title
        secondaryButton.isHidden = title == nil
        setNeedsLayout()
    }

    /// Replaces the items, keeping those already shown as they are and staggering in the new ones.
    func setItems(_ newItems: [UIView], top: CGFloat = 40, spacing: CGFloat = 28) {
        guard newItems.map(ObjectIdentifier.init) != items.map(ObjectIdentifier.init) else {
            return
        }
        for item in items where !newItems.contains(where: { $0 === item }) {
            item.removeFromSuperview()
        }
        let kept = newItems.prefix { item in items.contains { $0 === item } }.count
        items = newItems
        itemsTop = top
        itemSpacing = spacing
        shownCount = min(shownCount, kept)
        for (index, item) in newItems.enumerated() where item.superview == nil {
            scrollView.addSubview(item)
            if index >= shownCount {
                item.alpha = 0
            }
        }
        setNeedsLayout()
        if window != nil {
            stagger(after: Self.itemInterval)
        }
    }

    /// Starts the items' entrance once the page is on screen.
    func playEntrance() {
        if let header, header.alpha == 0 {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.firstItemDelay - Self.itemInterval))
                self?.show(header)
            }
        }
        stagger(after: Self.firstItemDelay)
    }

    private func stagger(after firstDelay: Double) {
        staggering?.cancel()
        staggering = Task { [weak self] in
            var delay = firstDelay
            while let self, shownCount < items.count {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else {
                    return
                }
                show(items[shownCount])
                shownCount += 1
                delay = Self.itemInterval
            }
        }
    }

    private func show(_ item: UIView) {
        layoutIfNeeded()
        if !UIAccessibility.isReduceMotionEnabled {
            item.transform = CGAffineTransform(translationX: 0, y: Self.rise)
        }
        UIView.animate(springDuration: 0.3, bounce: 0) {
            item.alpha = 1
            item.transform = .identity
        }
    }
}
