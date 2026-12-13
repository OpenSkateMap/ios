import ComponentKit
public import MapKit
import PinLayout
public import SpotModelKit
public import UIKit

// MARK: - MapDemoView

/// The introduction's map, played on a `DemoStageView`: Discover's pins and clusters over Barcelona, a finger that pans,
/// taps a cluster open, opens MACBA's spot sheet, pulls it up and swipes it away. Demo spots only: no database, no
/// network but MapKit's own tiles, no location.
public final class MapDemoView: UIView {

    // MARK: Static Properties

    /// The spot sheet's summary detent (SpotDetailKit's `smallDetentHeight`).
    private static let summaryHeight: CGFloat = 420
    private static let sheetTop: CGFloat = 54
    /// The pan the finger makes before it taps, in the stage's points.
    private static let pan = CGPoint(x: -70, y: -170)
    private static let cityMeters: CLLocationDistance = 5200
    private static let streetMeters: CLLocationDistance = 420

    // MARK: Properties

    private let stage = DemoStageView()
    private let mapView = MKMapView()
    private let sheet = UIView()
    private let grabber = UIView()
    private let page: UIView
    private let macba = SpotAnnotation(MapDemoSpots.macba)
    private lazy var annotations = MapDemoSpots.all.map { $0.id == macba.id ? macba : SpotAnnotation($0) }
    private var isMapReady = false
    /// The one camera move under way, replaced by the next and cancelled by a reset.
    private var flight: Task<Void, Never>?
    private var showsTitles = false

    // MARK: Lifecycle

    /// `page` makes the spot sheet's page for a spot (SpotDetailKit's, through the app).
    public init(page: (SpotIndex, SpotDetail, City) -> UIView) {
        self.page = page(MapDemoSpots.macba, MapDemoSpots.detail(of: MapDemoSpots.macba), MapDemoSpots.barcelona)
        super.init(frame: .zero)

        setupMap()
        setupSheet()
        stage.screen.insertSubview(mapView, at: 0)
        stage.screen.insertSubview(sheet, aboveSubview: mapView)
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

    private static func interpolate(_ from: MKCoordinateRegion,
                                    _ to: MKCoordinateRegion,
                                    _ progress: CGFloat) -> MKCoordinateRegion {
        let start = MKMapPoint(from.center)
        let end = MKMapPoint(to.center)
        let center = MKMapPoint(x: start.x + (end.x - start.x) * progress, y: start.y + (end.y - start.y) * progress)
        let scale = pow(to.span.longitudeDelta / from.span.longitudeDelta, Double(progress))
        let latitudeScale = pow(to.span.latitudeDelta / from.span.latitudeDelta, Double(progress))
        return MKCoordinateRegion(
            center: center.coordinate,
            span: MKCoordinateSpan(
                latitudeDelta: from.span.latitudeDelta * latitudeScale,
                longitudeDelta: from.span.longitudeDelta * scale,
            ),
        )
    }

    private static func mapPointsPerPoint(_ region: MKCoordinateRegion, width: CGFloat) -> Double {
        let west = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude,
            longitude: region.center.longitude - region.span.longitudeDelta / 2,
        ))
        let east = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude,
            longitude: region.center.longitude + region.span.longitudeDelta / 2,
        ))
        return (east.x - west.x) / width
    }

    // MARK: Functions

    private func setupMap() {
        mapView.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        mapView.selectableMapFeatures = []
        mapView.pointOfInterestFilter = .excludingAll
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.showsUserLocation = false
        mapView.isUserInteractionEnabled = false
        mapView.delegate = self
        mapView.register(SpotAnnotationView.self, forAnnotationViewWithReuseIdentifier: SpotAnnotationView.reuseIdentifier)
        mapView.register(
            SpotClusterAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: SpotClusterAnnotationView.reuseIdentifier,
        )
    }

    private func setupSheet() {
        sheet.backgroundColor = .systemBackground
        sheet.layer.cornerRadius = 30
        sheet.layer.cornerCurve = .continuous
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        sheet.clipsToBounds = true
        grabber.backgroundColor = .tertiaryLabel
        grabber.layer.cornerRadius = 2.5
        sheet.addSubview(page)
        sheet.addSubview(grabber)
    }

    private func layoutScreen(_ size: CGSize) {
        mapView.frame = CGRect(origin: .zero, size: size)
        sheet.bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height - Self.sheetTop)
        page.pin
            .top()
            .horizontally()
            .height(sheet.bounds.height)
        grabber.pin
            .top(5)
            .hCenter()
            .width(36)
            .height(5)
        reset()
    }

    private func reset() {
        let size = stage.screenSize
        guard size.height > 0 else {
            return
        }
        flight?.cancel()
        for selected in mapView.selectedAnnotations {
            mapView.deselectAnnotation(selected, animated: false)
        }
        setSheet(top: size.height)
        mapView.setRegion(startRegion(), animated: false)
    }

    /// Before the pan, so the pan ends with MACBA's cluster in the middle.
    private func startRegion() -> MKCoordinateRegion {
        let size = stage.screenSize
        let region = MKCoordinateRegion(
            center: macba.coordinate,
            latitudinalMeters: Self.cityMeters * size.height / size.width,
            longitudinalMeters: Self.cityMeters,
        )
        let perPoint = Self.mapPointsPerPoint(region, width: size.width)
        let center = MKMapPoint(macba.coordinate)
        return MKCoordinateRegion(
            center: MKMapPoint(x: center.x + Self.pan.x * perPoint, y: center.y + Self.pan.y * perPoint).coordinate,
            span: region.span,
        )
    }

    /// MACBA and its neighbour apart, MACBA a little high so the sheet leaves it in view.
    private func streetRegion(sheetHeight: CGFloat) -> MKCoordinateRegion {
        let size = stage.screenSize
        let region = MKCoordinateRegion(
            center: macba.coordinate,
            latitudinalMeters: Self.streetMeters * size.height / size.width,
            longitudinalMeters: Self.streetMeters,
        )
        let perPoint = Self.mapPointsPerPoint(region, width: size.width)
        let center = MKMapPoint(macba.coordinate)
        let below = size.height / 2 - (size.height - sheetHeight) / 2
        return MKCoordinateRegion(center: MKMapPoint(x: center.x, y: center.y + below * perPoint).coordinate, span: region.span)
    }

    private func play(on stage: DemoStageView) async throws {
        let size = stage.screenSize
        try await stage.wait(1)
        try await panToMACBA(on: stage, size: size)
        try await stage.wait(0.4)
        let cluster = clusterPoint() ?? CGPoint(x: size.width / 2, y: size.height / 2)
        try await stage.tap(at: cluster) {
            zoom(to: streetRegion(sheetHeight: 0), on: stage)
        }
        try await stage.wait(1.4)
        let pin = pinPoint() ?? CGPoint(x: size.width / 2, y: size.height / 2)
        try await stage.tap(at: pin) {
            openSheet(on: stage)
        }
        try await stage.wait(1.4)
        try await pullSheetUp(on: stage, size: size)
        try await stage.wait(1.8)
        try await swipeSheetAway(on: stage, size: size)
        try await stage.hideFinger()
        try await stage.wait(0.4)
        try await stage.crossfade { self.reset() }
        try await stage.wait(0.4)
    }

    private func panToMACBA(on stage: DemoStageView, size: CGSize) async throws {
        let start = startRegion()
        let from = CGPoint(x: size.width * 0.62, y: size.height * 0.66)
        let to = CGPoint(x: from.x + Self.pan.x, y: from.y + Self.pan.y)
        let perPoint = Self.mapPointsPerPoint(start, width: size.width)
        let origin = MKMapPoint(start.center)
        guard !stage.reducesMotion else {
            return
        }
        try await stage.drag(from: from, to: to, duration: 0.9) { [mapView] progress in
            let center = MKMapPoint(
                x: origin.x - Self.pan.x * progress * perPoint,
                y: origin.y - Self.pan.y * progress * perPoint,
            )
            mapView.setCenter(center.coordinate, animated: false)
        }
    }

    /// Frame by frame: MapKit's own zoom in sometimes left a cluster unsplit until the next move.
    private func zoom(to region: MKCoordinateRegion, on stage: DemoStageView, duration: Double = 0.9) {
        guard !stage.reducesMotion else {
            stage.fade { self.mapView.setRegion(region, animated: false) }
            return
        }
        let from = mapView.region
        flight?.cancel()
        flight = Task { [weak self] in
            try? await stage.animate(duration: duration) { progress in
                self?.mapView.setRegion(Self.interpolate(from, region, progress), animated: false)
            }
        }
    }

    private func openSheet(on stage: DemoStageView) {
        let size = stage.screenSize
        let open = { [self] in
            mapView.selectAnnotation(macba, animated: !stage.reducesMotion)
            mapView.setRegion(streetRegion(sheetHeight: Self.summaryHeight), animated: !stage.reducesMotion)
            setSheet(top: size.height - Self.summaryHeight)
        }
        guard !stage.reducesMotion else {
            stage.fade(open)
            return
        }
        mapView.selectAnnotation(macba, animated: true)
        zoom(to: streetRegion(sheetHeight: Self.summaryHeight), on: stage, duration: 0.5)
        UIView.animate(springDuration: 0.5, bounce: 0) {
            self.setSheet(top: size.height - Self.summaryHeight)
        }
    }

    private func pullSheetUp(on stage: DemoStageView, size: CGSize) async throws {
        let summaryTop = size.height - Self.summaryHeight
        guard !stage.reducesMotion else {
            try await stage.crossfade { self.setSheet(top: Self.sheetTop) }
            return
        }
        let from = CGPoint(x: size.width * 0.5, y: summaryTop + 40)
        let to = CGPoint(x: from.x, y: Self.sheetTop + 60)
        try await stage.drag(from: from, to: to, duration: 0.7) { [weak self] progress in
            self?.setSheet(top: summaryTop + (Self.sheetTop - summaryTop) * progress)
        }
    }

    private func swipeSheetAway(on stage: DemoStageView, size: CGSize) async throws {
        let close = { [self] in
            setSheet(top: size.height)
            mapView.deselectAnnotation(macba, animated: !stage.reducesMotion)
        }
        guard !stage.reducesMotion else {
            try await stage.crossfade(close)
            return
        }
        let from = CGPoint(x: size.width * 0.5, y: Self.sheetTop + 40)
        let to = CGPoint(x: from.x, y: size.height * 0.62)
        try await stage.drag(from: from, to: to, duration: 0.45) { [weak self] progress in
            self?.setSheet(top: Self.sheetTop + (to.y - from.y) * progress)
        }
        UIView.animate(springDuration: 0.35, bounce: 0) {
            self.setSheet(top: size.height)
        }
        mapView.deselectAnnotation(macba, animated: true)
    }

    private func setSheet(top: CGFloat) {
        sheet.frame.origin = CGPoint(x: 0, y: top)
    }

    private func clusterPoint() -> CGPoint? {
        let cluster = mapView.annotations
            .compactMap { $0 as? MKClusterAnnotation }
            .first { $0.memberAnnotations.contains { $0 === macba } }
        guard let view = cluster.flatMap({ mapView.view(for: $0) }) else {
            return pinPoint()
        }
        return mapView.convert(CGPoint(x: view.bounds.midX, y: PinArt.side / 2), from: view)
    }

    private func pinPoint() -> CGPoint? {
        guard let view = mapView.view(for: macba) else {
            return nil
        }
        return mapView.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), from: view)
    }

    private func updateTitles() {
        let metersAcross = mapView.visibleMapRect.width / MKMapPointsPerMeterAtLatitude(mapView.centerCoordinate.latitude)
        showsTitles = metersAcross < 3000
        for annotation in annotations {
            (mapView.view(for: annotation) as? SpotAnnotationView)?.showsTitle = showsTitles
        }
    }

}

// MARK: MKMapViewDelegate

extension MapDemoView: MKMapViewDelegate {
    public func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case let cluster as MKClusterAnnotation:
            return mapView.dequeueReusableAnnotationView(withIdentifier: SpotClusterAnnotationView.reuseIdentifier, for: cluster)

        case let spot as SpotAnnotation:
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: SpotAnnotationView.reuseIdentifier, for: spot)
            (view as? SpotAnnotationView)?.showsTitle = showsTitles
            return view

        default:
            return nil
        }
    }

    public func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered _: Bool) {
        // INVARIANT: no annotations before the first render (the map tab's rule).
        guard !isMapReady else {
            return
        }
        isMapReady = true
        mapView.addAnnotations(annotations)
    }

    public func mapView(_: MKMapView, regionDidChangeAnimated _: Bool) {
        updateTitles()
    }
}
