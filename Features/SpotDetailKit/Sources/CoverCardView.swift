import ComponentKit
import FactoryKit
import ImageKit
import PinLayout
import SpotModelKit
import UIKit

// MARK: - CoverCardView

final class CoverCardView: UIView {

    // MARK: Static Properties

    private static let pageGap: CGFloat = 12
    private static let prefetchedPages = 2

    // MARK: Computed Properties

    /// The cover as a link's preview: never a photo still waiting for a curator, which only its sender sees.
    var publishedImage: UIImage? {
        guard let first = pages.first, !first.isPending else {
            return nil
        }
        return slots.first?.imageView.image
    }

    private(set) var currentPage: Int {
        get { pageControl.currentPage }
        set {
            pageControl.currentPage = newValue
            updateAccessibilityValue()
        }
    }

    // MARK: Properties

    var preferredHeight: CGFloat = 220
    var onOpen: ((Int) -> Void)?
    /// Whether the card is on screen: the sheet is up, uncovered, and the card isn't scrolled away.
    var isOnScreen = false {
        didSet {
            if isOnScreen != oldValue {
                renderClip()
            }
        }
    }

    let clipPlayback = ClipPlayback(cache: Container.shared.clipCache())
    private(set) var pages = [GalleryPhoto]()

    private let artView = SpotArtView()
    private let pager = UIScrollView().softEdges()
    private let pageControl = UIPageControl()
    private var slots = [CoverSlotView]()
    private let prefetcher = PhotoPrefetcher()
    private let clipView = ClipLayerView(revealDuration: 0.3)
    private var autoplayObservers = [any NSObjectProtocol]()
    @LazyInjected(\.photoURLBuilder) private var urlBuilder
    private var spotID: String?
    private var scale: CGFloat = 3
    private var pageWidth: CGFloat = 0

    // MARK: Lifecycle

    override init(frame: CGRect) {
        super.init(frame: frame)

        clipsToBounds = true
        layer.cornerRadius = SpotPageView.cardCornerRadius
        layer.cornerCurve = .continuous
        pager.isPagingEnabled = true
        pager.clipsToBounds = false
        pager.showsHorizontalScrollIndicator = false
        pager.alwaysBounceHorizontal = false
        pager.delegate = self
        pager.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        pageControl.hidesForSinglePage = true
        pageControl.overrideUserInterfaceStyle = .dark
        pageControl.backgroundStyle = .automatic
        pageControl.addAction(UIAction { [weak self] _ in
            guard let self else {
                return
            }
            show(page: pageControl.currentPage, animated: pageControl.interactionState != .continuous)
        }, for: .valueChanged)
        addSubview(artView)
        addSubview(pager)
        addSubview(pageControl)
        isAccessibilityElement = true
        accessibilityTraits = .image
        autoplayObservers = ClipAutoplay.changeNotifications.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.renderClip()
                }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    isolated deinit {
        for observer in autoplayObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: Overrides

    override func layoutSubviews() {
        super.layoutSubviews()

        artView.pin
            .all()
        let stride = bounds.width + Self.pageGap
        pager.pin
            .top()
            .bottom()
            .start()
            .width(stride)
        let pageSize = bounds.size
        pager.layoutRow(
            slots,
            spacing: Self.pageGap,
            insets: NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: Self.pageGap),
        ) { _ in pageSize }
        if clipView.superview != nil {
            clipView.pin
                .all()
        }
        if pageWidth != stride {
            pageWidth = stride
            pager.contentOffset.x = stride * CGFloat(currentPage)
        }
        pageControl.pin
            .bottom(4)
            .horizontally()
            .sizeToFit(.width)
        loadPages()
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: preferredHeight)
    }

    override func accessibilityIncrement() {
        show(page: currentPage + 1, animated: false)
    }

    override func accessibilityDecrement() {
        show(page: currentPage - 1, animated: false)
    }

    override func accessibilityActivate() -> Bool {
        guard !pages.isEmpty, let onOpen else {
            return false
        }
        onOpen(currentPage)
        return true
    }

    // MARK: Functions

    func show(_ spot: SpotIndex, photos: [SpotPhoto], pending: [String] = [], scale: CGFloat) {
        let pages = GalleryPhoto.pages(of: spot, photos: photos, pending: pending)
        artView.show(spot.kind)
        artView.isHidden = !pages.isEmpty
        self.scale = scale
        let spotChanged = spot.id != spotID
        if spotChanged {
            spotID = spot.id
            currentPage = 0
            pager.contentOffset.x = 0
        }
        let pagesChanged = pages != self.pages
        if pagesChanged {
            showPages(pages)
        }
        if spotChanged || pagesChanged {
            renderClip()
        }
        accessibilityLabel = pages.isEmpty ? spot.kind.title : SpotDetailKitStrings.Spot.Cover.A11y.label(spot.title)
        accessibilityTraits = pages.count > 1 ? [.image, .adjustable] : .image
        updateAccessibilityValue()
        setNeedsLayout()
    }

    func pageView(at page: Int) -> UIImageView? {
        slots.indices.contains(page) ? slots[page].imageView : nil
    }

    func show(page: Int, animated: Bool) {
        guard pages.indices.contains(page) else {
            return
        }
        currentPage = page
        pager.setContentOffset(CGPoint(x: (bounds.width + Self.pageGap) * CGFloat(page), y: 0), animated: animated)
        loadPages()
        if !animated {
            renderClip()
        }
    }

    private func showPages(_ pages: [GalleryPhoto]) {
        self.pages = pages
        while slots.count < pages.count {
            let slot = CoverSlotView()
            pager.addSubview(slot)
            slots.append(slot)
        }
        while slots.count > pages.count {
            slots.removeLast().removeFromSuperview()
        }
        for (slot, page) in zip(slots, pages) {
            slot.show(page)
        }
        pageControl.numberOfPages = pages.count
        currentPage = min(currentPage, max(pages.count - 1, 0))
        pageWidth = 0
    }

    /// The settled page's clip plays while the card is on screen; paging away, it stops only once the next page lands.
    private func renderClip() {
        prefetchNextPages()
        let autoplay = ClipAutoplay.isAllowed
        for (slot, page) in zip(slots, pages) {
            slot.showsPlayGlyph(!autoplay && page.clip != nil)
        }
        guard isOnScreen, autoplay, pages.indices.contains(currentPage), let clip = pages[currentPage].clip,
              let url = urlBuilder.clipURL(for: clip.key) else {
            clipPlayback.release(clipView)
            clipView.removeFromSuperview()
            return
        }
        let pageView = slots[currentPage].imageView
        // INVARIANT: Inside the photo, so it leaves the slot with it while the photo is out in the viewer.
        if clipView.superview !== pageView {
            pageView.addSubview(clipView)
            clipView.frame = pageView.bounds
        }
        clipPlayback.show(url, in: clipView)
    }

    /// While the card is on screen, the photo after the next one (`loadPages` loads one page either side) comes in ahead,
    /// and so do the next pages' clips when clips play by themselves. The settled page's clip stays in the set, so paging
    /// on never cancels the download its play is about to join.
    private func prefetchNextPages() {
        guard isOnScreen, pages.indices.contains(currentPage) else {
            prefetcher.cancel()
            return
        }
        let ahead = pages[currentPage..<min(currentPage + 1 + Self.prefetchedPages, pages.count)]
        prefetcher.prefetch(
            photoKeys: ahead.dropFirst(2).compactMap(\.key),
            clipKeys: ClipAutoplay.isAllowed ? ahead.compactMap(\.clip?.key) : [],
            size: .card,
            scale: scale,
        )
    }

    private func updateAccessibilityValue() {
        guard pages.indices.contains(currentPage) else {
            accessibilityValue = nil
            return
        }
        let position = currentPage + 1
        if pages[currentPage].isPending {
            accessibilityValue = [
                pages.count > 1 ? SpotDetailKitStrings.Spot.Cover.A11y.position(position, pages.count) : nil,
                SpotDetailKitStrings.Spot.Cover.pending,
            ].compactMap(\.self).joined(separator: ", ")
            return
        }
        accessibilityValue =
            switch (pages.count > 1, pages[currentPage].credit) {
            case (true, let credit?): SpotDetailKitStrings.Spot.Cover.A11y.positionAndCredit(position, pages.count, credit)
            case (true, nil): SpotDetailKitStrings.Spot.Cover.A11y.position(position, pages.count)
            case (false, let credit?): SpotDetailKitStrings.Spot.Cover.A11y.credit(credit)
            case (false, nil): ""
            }
    }

    private func loadPages() {
        guard !pages.isEmpty else {
            return
        }
        for index in max(currentPage - 1, 0)...min(currentPage + 1, pages.count - 1) {
            slots[index].load(pages[index], scale: scale)
        }
    }

}

// MARK: Actions

extension CoverCardView {
    @objc
    private func tapped() {
        guard !pages.isEmpty else {
            return
        }
        onOpen?(currentPage)
    }
}

// MARK: UIScrollViewDelegate

extension CoverCardView: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView.isTracking || scrollView.isDecelerating, bounds.width > 0 else {
            return
        }
        let page = Int((scrollView.contentOffset.x / (bounds.width + Self.pageGap)).rounded())
        guard pages.indices.contains(page), page != currentPage else {
            return
        }
        currentPage = page
        loadPages()
    }

    func scrollViewDidEndDragging(_: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            renderClip()
        }
    }

    func scrollViewDidEndDecelerating(_: UIScrollView) {
        renderClip()
    }

    func scrollViewDidEndScrollingAnimation(_: UIScrollView) {
        renderClip()
    }
}
