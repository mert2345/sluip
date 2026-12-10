import CarPlay
import CoreLocation
import MapKit
import MapLibre
import UIKit

private let sluipAmber = UIColor(red: 0.96, green: 0.65, blue: 0.14, alpha: 1)

// De kaart in het CarPlay-venster: dezelfde kaartstijl als in de app, met route, eigen positie en een camera die meerijdt.
class CarMapViewController: UIViewController, MLNMapViewDelegate, CLLocationManagerDelegate {
    var map: MLNMapView!
    var follow = true
    var altitude: Double = 750
    let locationManager = CLLocationManager()
    var lastLocation: CLLocation?
    var shownRoute = -1
    var styleReady = false
    var dark = true
    let me = MLNPointAnnotation()
    var meAdded = false

    static func styleURL(dark: Bool) -> URL {
        return URL(string: "https://mert2345.github.io/sluip/" + (dark ? "kaart-donker.json" : "kaart-licht.json"))!
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        dark = traitCollection.userInterfaceStyle != .light
        map = MLNMapView(frame: view.bounds, styleURL: CarMapViewController.styleURL(dark: dark))
        map.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        map.delegate = self
        map.logoView.isHidden = true
        map.compassView.isHidden = true
        map.setCenter(CLLocationCoordinate2D(latitude: 52.2, longitude: 5.3), zoomLevel: 6.5, animated: false)
        view.addSubview(map)
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.startUpdatingLocation()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        let nowDark = traitCollection.userInterfaceStyle != .light
        if nowDark != dark, map != nil {
            dark = nowDark
            styleReady = false
            shownRoute = -1
            map.styleURL = CarMapViewController.styleURL(dark: dark)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        lastLocation = l
        let s = CarState.shared
        s.position = l.coordinate
        if l.course >= 0 { s.heading = l.course }
        s.changed()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        let src = MLNShapeSource(identifier: "sluip-route", shape: nil, options: nil)
        style.addSource(src)
        let casing = MLNLineStyleLayer(identifier: "sluip-route-rand", source: src)
        casing.lineColor = NSExpression(forConstantValue: UIColor(red: 0.24, green: 0.15, blue: 0, alpha: 1))
        casing.lineWidth = NSExpression(forConstantValue: 13)
        casing.lineCap = NSExpression(forConstantValue: "round")
        casing.lineJoin = NSExpression(forConstantValue: "round")
        let line = MLNLineStyleLayer(identifier: "sluip-route", source: src)
        line.lineColor = NSExpression(forConstantValue: sluipAmber)
        line.lineWidth = NSExpression(forConstantValue: 8)
        line.lineCap = NSExpression(forConstantValue: "round")
        line.lineJoin = NSExpression(forConstantValue: "round")
        if let firstLabel = style.layers.first(where: { $0 is MLNSymbolStyleLayer }) {
            style.insertLayer(casing, below: firstLabel)
            style.insertLayer(line, below: firstLabel)
        } else {
            style.addLayer(casing)
            style.addLayer(line)
        }
        styleReady = true
        shownRoute = -1
        update(state: CarState.shared)
    }

    func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
        let id = "me"
        if let v = mapView.dequeueReusableAnnotationView(withIdentifier: id) { return v }
        let v = MLNAnnotationView(reuseIdentifier: id)
        v.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
        v.layer.cornerRadius = 14
        v.layer.borderWidth = 4
        v.layer.borderColor = UIColor.white.cgColor
        v.backgroundColor = sluipAmber
        return v
    }

    func update(state s: CarState) {
        guard map != nil else { return }
        if styleReady, shownRoute != s.routeVersion, let src = map.style?.source(withIdentifier: "sluip-route") as? MLNShapeSource {
            if s.route.count > 1 {
                var coords = s.route
                src.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
            } else {
                src.shape = nil
            }
            shownRoute = s.routeVersion
        }
        guard let p = lastLocation?.coordinate ?? s.position else { return }
        me.coordinate = p
        if !meAdded {
            map.addAnnotation(me)
            meAdded = true
        }
        if follow {
            let cam = MLNMapCamera(lookingAtCenter: p,
                                   altitude: s.navigating ? altitude : altitude * 2.2,
                                   pitch: s.navigating ? 55 : 0,
                                   heading: s.navigating ? s.heading : 0)
            map.setCamera(cam, withDuration: 0.9, animationTimingFunction: CAMediaTimingFunction(name: .linear))
        }
    }

    func pan(by offset: CGPoint) {
        guard map != nil else { return }
        follow = false
        let c = CGPoint(x: map.bounds.midX - offset.x, y: map.bounds.midY - offset.y)
        map.setCenter(map.convert(c, toCoordinateFrom: map), animated: false)
    }

    func zoom(by factor: Double) {
        guard map != nil else { return }
        if follow {
            altitude = min(max(altitude * factor, 250), 60000)
            update(state: CarState.shared)
        } else {
            map.setZoomLevel(map.zoomLevel + (factor < 1 ? 1 : -1), animated: true)
        }
    }
}

// Het CarPlay-scherm: kaartsjabloon met afslagaanwijzingen en aankomsttijd.
class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPMapTemplateDelegate {
    var interfaceController: CPInterfaceController?
    var carWindow: CPWindow?
    var mapTemplate: CPMapTemplate?
    var mapVC: CarMapViewController?
    var session: CPNavigationSession?
    var trip: CPTrip?
    var maneuver: CPManeuver?
    var lastKey = ""
    var lastRoute = -1
    var hintShown: Bool?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        self.interfaceController = interfaceController
        carWindow = window
        let vc = CarMapViewController()
        mapVC = vc
        window.rootViewController = vc
        let template = CPMapTemplate()
        mapTemplate = template
        template.mapDelegate = self
        template.automaticallyHidesNavigationBar = false
        func button(_ symbol: String, _ action: @escaping () -> Void) -> CPMapButton {
            let b = CPMapButton { _ in action() }
            b.image = UIImage(systemName: symbol)
            return b
        }
        template.mapButtons = [
            button("location.fill") { [weak self] in self?.mapVC?.follow = true; self?.refresh() },
            button("plus") { [weak self] in self?.mapVC?.zoom(by: 0.6) },
            button("minus") { [weak self] in self?.mapVC?.zoom(by: 1.6) },
            button("arrow.up.and.down.and.arrow.left.and.right") { [weak self] in self?.mapTemplate?.showPanningInterface(animated: true) }
        ]
        interfaceController.setRootTemplate(template, animated: false, completion: nil)
        CarState.shared.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        CarState.shared.onChange = nil
        session = nil
        trip = nil
        maneuver = nil
        hintShown = nil
        self.interfaceController = nil
        carWindow = nil
        mapVC = nil
        mapTemplate = nil
    }

    // Kaart verslepen: met de vinger, of met de pijlen in de versleepstand
    func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        mapVC?.follow = false
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didUpdatePanGestureWithTranslation translation: CGPoint, velocity: CGPoint) {
        mapVC?.pan(by: translation)
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        var o = CGPoint.zero
        if direction.contains(.left) { o.x += 90 }
        if direction.contains(.right) { o.x -= 90 }
        if direction.contains(.up) { o.y += 70 }
        if direction.contains(.down) { o.y -= 70 }
        mapVC?.pan(by: o)
    }

    func mapTemplateDidShowPanningInterface(_ mapTemplate: CPMapTemplate) {
        mapVC?.follow = false
        mapTemplate.trailingNavigationBarButtons = [CPBarButton(title: "Klaar") { [weak self] _ in
            self?.mapTemplate?.dismissPanningInterface(animated: true)
        }]
    }

    func mapTemplateDidDismissPanningInterface(_ mapTemplate: CPMapTemplate) {
        mapTemplate.trailingNavigationBarButtons = []
    }

    func refresh() {
        let s = CarState.shared
        mapVC?.update(state: s)
        guard let mapTemplate = mapTemplate else { return }
        if hintShown != !s.navigating {
            hintShown = !s.navigating
            mapTemplate.leadingNavigationBarButtons = s.navigating ? [] : [CPBarButton(title: "Start je route op de iPhone") { _ in }]
        }
        if s.navigating {
            if session == nil || lastRoute != s.routeVersion {
                session?.cancelTrip()
                let zero = CLLocationCoordinate2D(latitude: 0, longitude: 0)
                let origin = MKMapItem(placemark: MKPlacemark(coordinate: s.position ?? s.route.first ?? zero))
                let destination = MKMapItem(placemark: MKPlacemark(coordinate: s.route.last ?? s.position ?? zero))
                destination.name = s.dest
                let choice = CPRouteChoice(summaryVariants: [s.dest], additionalInformationVariants: [], selectionSummaryVariants: [])
                let t = CPTrip(origin: origin, destination: destination, routeChoices: [choice])
                trip = t
                session = mapTemplate.startNavigationSession(for: t)
                lastRoute = s.routeVersion
                lastKey = ""
            }
            guard let session = session, let trip = trip else { return }
            let toTurn = CPTravelEstimates(distanceRemaining: Measurement(value: s.distM, unit: UnitLength.meters), timeRemaining: 0)
            if s.maneuverKey != lastKey {
                let m = CPManeuver()
                m.instructionVariants = [s.text]
                m.symbolImage = UIImage(systemName: s.symbol)
                m.initialTravelEstimates = toTurn
                session.upcomingManeuvers = [m]
                maneuver = m
                lastKey = s.maneuverKey
            }
            if let m = maneuver {
                session.updateEstimates(toTurn, for: m)
            }
            let total = CPTravelEstimates(distanceRemaining: Measurement(value: s.leftM, unit: UnitLength.meters), timeRemaining: s.remS)
            mapTemplate.updateEstimates(total, for: trip)
        } else if let session = session {
            session.finishTrip()
            self.session = nil
            trip = nil
            maneuver = nil
            lastKey = ""
        }
    }
}
