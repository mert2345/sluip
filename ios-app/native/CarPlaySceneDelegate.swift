import CarPlay
import MapKit
import UIKit

private let sluipAmber = UIColor(red: 0.96, green: 0.65, blue: 0.14, alpha: 1)

// De kaart in het CarPlay-venster: route, eigen positie en een camera die meerijdt.
class CarMapViewController: UIViewController, MKMapViewDelegate {
    let map = MKMapView()
    var follow = true
    var shownRoute = -1
    var line: MKPolyline?
    let me = MKPointAnnotation()
    var meAdded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        map.frame = view.bounds
        map.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        map.delegate = self
        map.showsCompass = false
        map.showsTraffic = true
        map.pointOfInterestFilter = .excludingAll
        view.addSubview(map)
    }

    func update(state s: CarState) {
        if shownRoute != s.routeVersion {
            if let old = line { map.removeOverlay(old) }
            if s.route.count > 1 {
                let l = MKPolyline(coordinates: s.route, count: s.route.count)
                map.addOverlay(l, level: .aboveRoads)
                line = l
            } else {
                line = nil
            }
            shownRoute = s.routeVersion
        }
        guard let p = s.position else { return }
        me.coordinate = p
        if !meAdded {
            map.addAnnotation(me)
            meAdded = true
        }
        if follow {
            let cam = MKMapCamera(lookingAtCenter: p,
                                  fromDistance: s.navigating ? 750 : 1600,
                                  pitch: s.navigating ? 55 : 0,
                                  heading: s.navigating ? s.heading : 0)
            map.setCamera(cam, animated: true)
        }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let l = overlay as? MKPolyline {
            let r = MKPolylineRenderer(polyline: l)
            r.strokeColor = sluipAmber
            r.lineWidth = 9
            r.lineCap = .round
            r.lineJoin = .round
            return r
        }
        return MKOverlayRenderer(overlay: overlay)
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        let id = "me"
        let v = mapView.dequeueReusableAnnotationView(withIdentifier: id) ?? MKAnnotationView(annotation: annotation, reuseIdentifier: id)
        v.annotation = annotation
        let size: CGFloat = 30
        v.image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
            UIColor.white.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
            sluipAmber.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 4, y: 4, width: size - 8, height: size - 8))
        }
        return v
    }
}

// Het CarPlay-scherm: kaartsjabloon met afslagaanwijzingen en aankomsttijd.
class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPMapTemplateDelegate {
    var interfaceController: CPInterfaceController?
    var carWindow: CPWindow?
    let mapTemplate = CPMapTemplate()
    var mapVC: CarMapViewController?
    var session: CPNavigationSession?
    var trip: CPTrip?
    var maneuver: CPManeuver?
    var lastKey = ""
    var lastRoute = -1

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        self.interfaceController = interfaceController
        carWindow = window
        let vc = CarMapViewController()
        mapVC = vc
        window.rootViewController = vc
        mapTemplate.mapDelegate = self
        let recenter = CPMapButton { [weak self] _ in
            self?.mapVC?.follow = true
            self?.refresh()
        }
        recenter.image = UIImage(systemName: "location.fill")
        mapTemplate.mapButtons = [recenter]
        interfaceController.setRootTemplate(mapTemplate, animated: false, completion: nil)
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
        self.interfaceController = nil
        carWindow = nil
        mapVC = nil
    }

    func refresh() {
        let s = CarState.shared
        mapVC?.update(state: s)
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
