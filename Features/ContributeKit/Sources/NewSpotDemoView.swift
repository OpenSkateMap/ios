import ComponentKit
import IdentifiedCollections
import LibraryMatchKit
import MapKit
import PhotoUploadKit
import PinLayout
import SpotModelKit
public import UIKit

// MARK: - NewSpotDemoView

/// The introduction's spot creation, played on a `DemoStageView` with New Spot's own views: a finger drops the pin at
/// Fòrum, adds two of the shots found from there, and sends it. Demo values only: nothing reaches the outbox, the photo
/// library, the network (but MapKit's tiles) or location.
public final class NewSpotDemoView: UIView {

    // MARK: Static Properties

    private static let forum = CLLocationCoordinate2D(latitude: 41.4113, longitude: 2.2203)
    private static let pan = CGPoint(x: -60, y: -110)
    private static let sheetTop: CGFloat = 14
    private static let barHeight: CGFloat = 52
    private nonisolated static let shots = [
        ContributeKitFiles.demoShot1,
        ContributeKitFiles.demoShot2,
        ContributeKitFiles.demoShot3,
    ]

    /// The shots the suggestions show, by asset id, from the app's bundle; it never asks for or reads the library.
    private static var library: PhotoLibrary {
        PhotoLibrary {
            .notDetermined
        } requestAccess: {
            .notDetermined
        } changes: { _ in
            LibraryChanges(isComplete: true, assets: [], deletedIDs: [], token: nil)
        } assets: { _, _ in
            []
        } image: { _, _ in
            nil
        } images: { assetID, _ in
            AsyncStream { continuation in
                if let index = Int(assetID), shots.indices.contains(index),
                   let image = UIImage(contentsOfFile: shots[index].url.path) {
                    continuation.yield(image)
                }
                continuation.finish()
            }
        } imageData: { _ in
            nil
        } readable: { _ in
            []
        }
    }

    // MARK: Properties

    private let stage = DemoStageView()

    private let mapView = MKMapView()
    private let pinView = CenterPinView()
    private let hintLabel = InsetLabel()
    private let pinBar = UINavigationBar()

    private let dimming = UIView()
    private let sheet = UIView()
    private let formBar = UINavigationBar()
    private let submitButton = UIButton(configuration: .primaryCapsule(title: ContributeKitStrings.NewSpot.Submit.publicMap))
    private let content = UIView()
    private let form = FormStackView()
    private let cover = NewSpotCoverView()
    private let suggestions = NewSpotSuggestionsView(library: NewSpotDemoView.library)
    private let namePill = NamePillView()
    private let locationRow = FormRowButton(glyph: UIImage(systemName: "mappin.and.ellipse"), title: "")
    private let locationMap = SpotLocationMapView()
    private let kindRow = FormRowButton(
        glyph: UIImage(systemName: "square.grid.2x2"),
        title: ContributeKitStrings.NewSpot.Kind.title,
        accessory: .upDown,
    )
    private let submitted = UIView()
    private let checkView = UIImageView()
    private let headlineLabel = Label()
    private let nameLabel = Label()
    private let messageLabel = Label()
    private var timeline = ReviewTimelineView(isEdit: false, stage: .sending, typicalWait: nil)

    private lazy var cards = Self.shots.indices.map { Self.card(at: $0) }
    private lazy var photos = Self.shots.map { Self.photo(of: $0) }

    // MARK: Lifecycle

    override public init(frame: CGRect) {
        super.init(frame: frame)

        setupPinScreen()
        setupSheet()
        setupSubmitted()
        dimming.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        for view in [mapView, pinView, hintLabel, pinBar, dimming, sheet] {
            stage.screen.addSubview(view)
        }
        stage.layout = { [weak self] size in self?.layoutScreen(size) }
        stage.reset = { [weak self] in self?.reset() }
        stage.script = { [weak self] stage in try await self?.play(on: stage) }
        addSubview(stage)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Overrides

    override public func layoutSubviews() {
        super.layoutSubviews()

        stage.pin
            .all()
    }

    // MARK: Static Functions

    private static func card(at index: Int) -> LibraryMatchCard {
        LibraryMatchCard(
            match: LibraryMatch(
                account: "demo",
                assetID: String(index),
                spotID: "demo-forum",
                day: "2026-06-0\(index + 1)",
                takenAt: Date(timeIntervalSince1970: 1_780_000_000 + Double(index) * 86400),
                distanceMeters: 20,
                score: 1,
            ),
            spotTitle: "Fòrum",
        )
    }

    private static func photo(of file: ContributeKitFile) -> NewSpotForm.Photo {
        let jpeg = (try? Data(contentsOf: file.url)) ?? Data()
        let size = UIImage(data: jpeg)?.size ?? CGSize(width: 900, height: 1200)
        var added = NewSpotForm.Photo.Added(credit: .mine)
        added.state = .ready(PreparedPhoto(jpeg: jpeg, width: Int(size.width), height: Int(size.height), thumbhash: ""))
        return NewSpotForm.Photo(added)
    }

    // MARK: Functions

    private func setupPinScreen() {
        mapView.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        mapView.pointOfInterestFilter = .excludingAll
        mapView.showsCompass = false
        mapView.showsUserLocation = false
        mapView.isUserInteractionEnabled = false
        hintLabel.text = ContributeKitStrings.AdjustPin.hint
        hintLabel.font = .preferredFont(forTextStyle: .subheadline, weight: .semibold)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.backgroundColor = .systemBackground.withAlphaComponent(0.9)
        hintLabel.layer.cornerRadius = 14
        hintLabel.layer.cornerCurve = .continuous
        hintLabel.clipsToBounds = true
        let item = UINavigationItem(title: ContributeKitStrings.AdjustPin.dropTitle)
        item.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel)
        let done = UIBarButtonItem(systemItem: .done)
        done.style = .prominent
        item.rightBarButtonItem = done
        pinBar.items = [item]
    }

    private func setupSheet() {
        sheet.backgroundColor = .systemBackground
        sheet.layer.cornerRadius = 30
        sheet.layer.cornerCurve = .continuous
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        sheet.clipsToBounds = true
        let item = UINavigationItem(title: ContributeKitStrings.NewSpot.title)
        item.leftBarButtonItem = UIBarButtonItem(systemItem: .close)
        formBar.items = [item]
        namePill.field.text = "Fòrum"
        locationRow.title = "Fòrum"
        locationRow.subtitle = "Sant Martí, Barcelona"
        locationRow.accessory = .more
        locationMap.showsPin = false
        locationRow.attachedView = locationMap
        locationMap.show(Self.forum)
        kindRow.value = SpotKind.plaza.title
        form.add(cover, spacingBefore: 16)
        form.add(suggestions, spacingBefore: 24)
        form.add(namePill, spacingBefore: 24)
        form.add(FormCardView(rows: [locationRow]), spacingBefore: 12)
        form.add(FormCardView(rows: [kindRow]), spacingBefore: 12)
        content.addSubview(form)
        sheet.addSubview(content)
        submitButton.isUserInteractionEnabled = false
        content.addSubview(submitButton)
        sheet.addSubview(formBar)
    }

    private func setupSubmitted() {
        checkView.contentMode = .center
        checkView.image = UIImage(systemName: "checkmark.circle.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 72, weight: .regular))
            .withTintColor(.systemGreen, renderingMode: .alwaysOriginal)
        headlineLabel.text = ContributeKitStrings.SpotSubmitted.title
        headlineLabel.font = .preferredFont(forTextStyle: .title3, weight: .semibold)
        headlineLabel.textAlignment = .center
        headlineLabel.numberOfLines = 0
        nameLabel.text = "Fòrum"
        nameLabel.font = .preferredFont(forTextStyle: .title1, weight: .bold)
        nameLabel.textAlignment = .center
        messageLabel.text = ContributeKitStrings.SpotSubmitted.message
        messageLabel.font = .preferredFont(forTextStyle: .subheadline)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        submitted.backgroundColor = .systemBackground
        for view in [checkView, headlineLabel, nameLabel, messageLabel, timeline] {
            submitted.addSubview(view)
        }
        sheet.addSubview(submitted)
    }

    private func layoutScreen(_ size: CGSize) {
        mapView.frame = CGRect(origin: .zero, size: size)
        pinBar.pin
            .top(8)
            .horizontally()
            .height(Self.barHeight)
        hintLabel.pin
            .below(of: pinBar)
            .hCenter()
            .width(min(360, size.width - 32))
            .marginTop(8)
            .sizeToFit(.width)
        pinView.placeTip(at: CGPoint(x: size.width / 2, y: size.height / 2))
        dimming.frame = CGRect(origin: .zero, size: size)
        sheet.bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height - Self.sheetTop)
        formBar.pin
            .top(4)
            .horizontally()
            .height(Self.barHeight)
        content.pin
            .below(of: formBar)
            .horizontally()
            .bottom()
        submitted.frame = content.frame
        layoutForm()
        layoutSubmitted()
        reset()
    }

    private func layoutForm() {
        form.pin
            .top(4)
            .horizontally(16)
            .sizeToFit(.width)
        submitButton.pin
            .bottom(24)
            .horizontally(16)
            .height(submitButton.capsuleHeight(fitting: content.bounds.width - 32))
    }

    private func layoutSubmitted() {
        let width = submitted.bounds.width - 40
        checkView.pin
            .top(24)
            .hCenter()
            .size(96)
        headlineLabel.pin
            .below(of: checkView)
            .start(20)
            .width(width)
            .marginTop(16)
            .sizeToFit(.width)
        nameLabel.pin
            .below(of: headlineLabel)
            .start(20)
            .width(width)
            .marginTop(6)
            .sizeToFit(.width)
        messageLabel.pin
            .below(of: nameLabel)
            .start(20)
            .width(width)
            .marginTop(16)
            .sizeToFit(.width)
        timeline.pin
            .below(of: messageLabel)
            .start(20)
            .width(width)
            .height(timeline.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
            .marginTop(24)
    }

    private func reset() {
        let size = stage.screenSize
        guard size.height > 0 else {
            return
        }
        mapView.setRegion(
            MKCoordinateRegion(center: startCenter(), span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)),
            animated: false,
        )
        setSheet(top: size.height)
        showPhotos(0)
        submitted.isHidden = true
        submitted.transform = .identity
        content.transform = .identity
        content.alpha = 1
        formBar.alpha = 1
        showTimeline(.sending)
    }

    /// Before the pan, so the pan ends with the pin on Fòrum.
    private func startCenter() -> CLLocationCoordinate2D {
        let span = MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)
        let perPoint = mapPointsPerPoint(span)
        let target = MKMapPoint(Self.forum)
        return MKMapPoint(x: target.x + Self.pan.x * perPoint, y: target.y + Self.pan.y * perPoint).coordinate
    }

    private func mapPointsPerPoint(_ span: MKCoordinateSpan) -> Double {
        let west = MKMapPoint(CLLocationCoordinate2D(
            latitude: Self.forum.latitude,
            longitude: Self.forum.longitude - span.longitudeDelta / 2,
        ))
        let east = MKMapPoint(CLLocationCoordinate2D(
            latitude: Self.forum.latitude,
            longitude: Self.forum.longitude + span.longitudeDelta / 2,
        ))
        return (east.x - west.x) / stage.screenSize.width
    }

    private func showPhotos(_ count: Int) {
        cover.show(IdentifiedArray(uniqueElements: photos.prefix(count)), canAddMore: true)
        suggestions.show(Array(cards.dropFirst(count)))
        layoutForm()
    }

    private func showTimeline(_ stage: ReviewTimelineView.Stage) {
        timeline.removeFromSuperview()
        timeline = ReviewTimelineView(isEdit: false, stage: stage, typicalWait: nil)
        submitted.addSubview(timeline)
        layoutSubmitted()
    }

    private func play(on stage: DemoStageView) async throws {
        let size = stage.screenSize
        try await stage.wait(1)
        try await dropPin(on: stage, size: size)
        try await stage.wait(0.5)
        try await stage.tap(at: barButtonPoint(in: pinBar, size: size)) {
            openSheet(on: stage)
        }
        try await stage.wait(1.2)
        for added in 1...2 {
            let tile = tilePoint(of: cards[added - 1]) ?? CGPoint(x: size.width / 2, y: size.height / 2)
            try await stage.tap(at: tile) {
                addPhotos(added, on: stage)
            }
            try await stage.wait(0.9)
        }
        try await stage.tap(at: submitPoint()) {
            submit(on: stage)
        }
        try await stage.hideFinger()
        try await stage.wait(1.4)
        try await advance(to: .withReviewers, on: stage)
        try await stage.wait(2.6)
        try await closeSheet(on: stage)
        try await stage.wait(0.8)
        try await stage.crossfade { self.reset() }
    }

    private func setSheet(top: CGFloat) {
        sheet.frame.origin = CGPoint(x: 0, y: top)
        let isUp = top < stage.screenSize.height
        dimming.alpha = isUp ? 1 : 0
        pinBar.alpha = isUp ? 0 : 1
        hintLabel.alpha = pinBar.alpha
    }

    private func dropPin(on stage: DemoStageView, size: CGSize) async throws {
        guard !stage.reducesMotion else {
            mapView.setCenter(Self.forum, animated: false)
            return
        }
        let start = MKMapPoint(startCenter())
        let perPoint = mapPointsPerPoint(MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004))
        let from = CGPoint(x: size.width * 0.6, y: size.height * 0.7)
        let to = CGPoint(x: from.x + Self.pan.x, y: from.y + Self.pan.y)
        pinView.setLifted(true)
        try await stage.drag(from: from, to: to, duration: 1) { [mapView] progress in
            let center = MKMapPoint(x: start.x - Self.pan.x * progress * perPoint, y: start.y - Self.pan.y * progress * perPoint)
            mapView.setCenter(center.coordinate, animated: false)
        }
        pinView.setLifted(false)
    }

    private func openSheet(on stage: DemoStageView) {
        guard !stage.reducesMotion else {
            stage.fade { self.setSheet(top: Self.sheetTop) }
            return
        }
        UIView.animate(springDuration: 0.5, bounce: 0) {
            self.setSheet(top: Self.sheetTop)
        }
    }

    private func addPhotos(_ count: Int, on stage: DemoStageView) {
        guard !stage.reducesMotion else {
            stage.fade { self.showPhotos(count) }
            return
        }
        UIView.animate(springDuration: 0.4, bounce: 0) {
            self.showPhotos(count)
            self.form.layoutIfNeeded()
        }
    }

    private func submit(on stage: DemoStageView) {
        submitted.isHidden = false
        guard !stage.reducesMotion else {
            submitted.isHidden = true
            stage.fade {
                self.submitted.isHidden = false
                self.formBar.alpha = 0
            }
            return
        }
        let width = sheet.bounds.width
        let direction: CGFloat = effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        submitted.transform = CGAffineTransform(translationX: width * direction, y: 0)
        checkView.addSymbolEffect(.drawOff, animated: false)
        UIView.animate(springDuration: 0.45, bounce: 0) {
            self.submitted.transform = .identity
            self.content.transform = CGAffineTransform(translationX: -width * direction * 0.3, y: 0)
            self.content.alpha = 0
            self.formBar.alpha = 0
        } completion: { _ in
            self.checkView.addSymbolEffect(.drawOn)
        }
    }

    private func advance(to stage: ReviewTimelineView.Stage, on demo: DemoStageView) async throws {
        try await demo.crossfade { self.showTimeline(stage) }
    }

    private func closeSheet(on stage: DemoStageView) async throws {
        let size = stage.screenSize
        guard !stage.reducesMotion else {
            try await stage.crossfade { self.setSheet(top: size.height) }
            return
        }
        UIView.animate(springDuration: 0.5, bounce: 0) {
            self.setSheet(top: size.height)
        }
        try await stage.wait(0.5)
    }

    /// The bar's trailing button, about where UIKit puts it.
    private func barButtonPoint(in bar: UINavigationBar, size: CGSize) -> CGPoint {
        let center = bar.convert(CGPoint(x: bar.bounds.midX, y: bar.bounds.midY), to: stage.screen)
        let inset: CGFloat = 40
        let x = effectiveUserInterfaceLayoutDirection == .rightToLeft ? inset : size.width - inset
        return CGPoint(x: x, y: center.y)
    }

    private func submitPoint() -> CGPoint {
        submitButton.convert(CGPoint(x: submitButton.bounds.midX, y: submitButton.bounds.midY), to: stage.screen)
    }

    private func tilePoint(of card: LibraryMatchCard) -> CGPoint? {
        guard let photo = suggestions.photoView(of: card.match.assetID) else {
            return nil
        }
        return photo.convert(CGPoint(x: photo.bounds.midX, y: photo.bounds.midY), to: stage.screen)
    }
}
