import CarPlay
import CoreLocation
import MapKit
import MapLibre
import UIKit

private let sluipAccent = UIColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 1)

// Een melding (flitser, politie, werkzaamheden, gevaar) op de kaart
class SluipMark: MLNPointAnnotation {
    var kind = "let"
}

// De kaart in het CarPlay-venster: dezelfde kaartstijl als in de app, met route, eigen positie en een camera die meerijdt.
class CarMapViewController: UIViewController, MLNMapViewDelegate, CLLocationManagerDelegate {
    var map: MLNMapView!
    var follow = true { didSet { if !follow { showWeg(false) } } }     // rondkijken: gewone kaart
    var altitude: Double = 300
    let lanePanel = UIStackView()
    var shownLaneCode = "-"
    let locationManager = CLLocationManager()
    var lastLocation: CLLocation?
    var shownRoute = -1
    var styleReady = false
    var dark = true { didSet { onDark?(dark) } }
    var onDark: ((Bool) -> Void)?
    let me = MLNPointAnnotation()
    // Vloeiend meebewegen: de gps meet maar één keer per seconde. Tussen twee metingen rekenen we per beeldje vooruit
    // (snelheid × richting) en schuiven we de getoonde plek zacht naar die voorspelling, zodat het pijltje niet meer schokt.
    var ticker: CADisplayLink?
    var shownCoord: CLLocationCoordinate2D?
    var shownHeading: Double = 0
    var lastTick: CFTimeInterval = 0
    var meAdded = false
    var shownMarks = -1
    var shownFlow = ""
    var markItems: [SluipMark] = []
    // Snelheid en maximumbord klein in de hoek rechtsonder, naast de kaartknoppen: niet aantikbaar
    let speedPanel = UIView()
    let speedLabel = UILabel()
    // Wegbeeld met rijstroken
    var shownWeg = -1
    var wegVisible = false
    var wegBack: [() -> Void] = []          // zet de verborgen kaartlagen terug
    var wegIndex = 0
    var wegHeading: Double = 0
    var wegSnapT: CFTimeInterval = 0        // laatste keer dat de auto op de lijn lag
    var wegZoom: Double = 0
    let limitSign = UIView()
    let limitLabel = UILabel()

    static func styleURL(dark: Bool) -> URL {
        return URL(string: "https://mert2345.github.io/sluip/" + (dark ? "kaart-donker-auto.json" : "kaart-licht-auto.json"))!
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
        setupMe()
        setupSpeed()
        setupLanes()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        // Als navigatie-app melden en nooit laten pauzeren: met de standaardinstelling zet iOS de gps stil zodra je stilstaat
        // en pakt hem pas weer op als hij zeker weet dat je rijdt; dat gaf 10-15 seconden achterstand bij het wegrijden.
        locationManager.activityType = .automotiveNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.startUpdatingLocation()
    }

    // De beeldklok moet van het autoscherm komen: een gewone CADisplayLink volgt het iPhone-scherm en staat stil
    // zodra de telefoon op slot gaat. Dan bewoog er niets meer en was het pijltje weg.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        startTicker()
    }

    func startTicker() {
        ticker?.invalidate()
        guard let screen = view.window?.screen else { return }
        guard let link = screen.displayLink(withTarget: self, selector: #selector(tick(_:))) else { return }
        link.preferredFramesPerSecond = 30
        link.add(to: .main, forMode: .common)
        ticker = link
    }

    deinit { ticker?.invalidate() }

    // Waar je nu waarschijnlijk bent: de laatste meting plus het stuk dat je sindsdien hebt gereden (hoogstens 2 seconden vooruit)
    func predicted() -> CLLocationCoordinate2D? {
        guard let l = lastLocation else { return CarState.shared.position }
        guard l.speed > 0.8, l.course >= 0 else { return l.coordinate }
        let dt = min(max(Date().timeIntervalSince(l.timestamp), 0), 2)
        let d = l.speed * dt
        let rad = l.course * .pi / 180
        let lat = l.coordinate.latitude + d * cos(rad) / 111_320
        let lon = l.coordinate.longitude + d * sin(rad) / (111_320 * cos(l.coordinate.latitude * .pi / 180))
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    @objc func tick(_ link: CADisplayLink) {
        guard map != nil, styleReady else { return }
        let s = CarState.shared
        guard s.navigating, follow, var target = predicted() else { shownCoord = nil; return }
        if s.wegOn, let w = snap(target, s) {
            wegSnapT = CACurrentMediaTime()
            wegHeading = w.1
            if wegVisible { target = w.0 }
        }
        let now = CACurrentMediaTime()
        let dt = lastTick == 0 ? 1.0 / 30 : min(now - lastTick, 0.1)
        lastTick = now
        // Zacht naar de voorspelling toe: binnen ±0,3 s bijgetrokken, grote sprongen (> 80 m) meteen
        let k = 1 - exp(-dt / 0.3)
        if var c = shownCoord, abs(c.latitude - target.latitude) < 0.0007, abs(c.longitude - target.longitude) < 0.0011 {
            c.latitude += (target.latitude - c.latitude) * k
            c.longitude += (target.longitude - c.longitude) * k
            shownCoord = c
        } else {
            shownCoord = target
        }
        let kmh = Double(s.speedKmh)
        wegZoom += ((kmh > 80 ? 17.3 : kmh > 45 ? 17.6 : 18) - wegZoom) * (wegZoom == 0 ? 1 : 1 - exp(-dt / 0.8))
        var diff = (wegVisible ? wegHeading : s.heading) - shownHeading
        diff = (diff + 540).truncatingRemainder(dividingBy: 360) - 180
        shownHeading = (shownHeading + diff * (1 - exp(-dt / 0.4)) + 360).truncatingRemainder(dividingBy: 360)
        guard let c = shownCoord else { return }
        me.coordinate = c
        showMe()
        map.setCamera(driveCamera(c, s), withDuration: 0, animationTimingFunction: nil, edgePadding: drivePadding(s), completionHandler: nil)
    }

    func driveCamera(_ p: CLLocationCoordinate2D, _ s: CarState) -> MLNMapCamera {
        if wegVisible {
            // De plus- en minknop tellen mee (altitude); 60 graden is het maximum van de kaartbibliotheek
            let z = min(max(wegZoom - log2(altitude / 300), 14), 20)
            return MLNMapCamera(lookingAtCenter: p, altitude: MLNAltitudeForZoomLevel(z, 60, p.latitude, map.bounds.size), pitch: 60, heading: shownHeading)
        }
        // Tijdens de rit dichtbij, zodat je de straten om je heen ziet; bij hogere snelheid verder uitzoomen om vooruit te kijken
        let tens = (Double(s.speedKmh) / 10).rounded() * 10
        let far = 1 + min(max(tens - 30, 0), 100) / 100 * 1.6
        return MLNMapCamera(lookingAtCenter: p, altitude: altitude * far, pitch: 60, heading: shownHeading)
    }

    func drivePadding(_ s: CarState) -> UIEdgeInsets {
        // De auto iets onder het midden, zodat je verder vooruit kijkt
        let free = view.bounds.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom
        return UIEdgeInsets(top: max(0, free * 0.36), left: 0, bottom: 0, right: 0)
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
        s.nativeFix = Date()
        if l.course >= 0 { s.heading = l.course }
        if l.speed >= 0 { s.speedKmh = Int((l.speed * 3.6).rounded()) }
        updateSpeed(s)
        s.changed()
    }

    // Donker, half doorzichtig paneeltje met het getal, "km/u" en het ronde maximumbord (zelfde maten als #speedo en .lim in index.html)
    func setupSpeed() {
        speedPanel.translatesAutoresizingMaskIntoConstraints = false
        speedPanel.isUserInteractionEnabled = false
        speedPanel.isHidden = true
        speedPanel.backgroundColor = UIColor(red: 15 / 255, green: 20 / 255, blue: 23 / 255, alpha: 0.85)
        speedPanel.layer.cornerRadius = 10
        // Space Grotesk zit niet in de app; dan het systeemlettertype met vaste cijferbreedte, zodat het getal niet verspringt
        speedLabel.font = UIFont(name: "SpaceGrotesk-Bold", size: 16) ?? UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold)
        speedLabel.textColor = .white
        speedLabel.text = "0"
        let unit = UILabel()
        unit.font = UIFont.systemFont(ofSize: 7)
        unit.textColor = UIColor(red: 167 / 255, green: 176 / 255, blue: 189 / 255, alpha: 1)
        unit.text = "km/u"
        let column = UIStackView(arrangedSubviews: [speedLabel, unit])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 0
        // Europees maximumbord: witte cirkel, rode rand van 4 pt (#e11), zwart getal
        limitSign.translatesAutoresizingMaskIntoConstraints = false
        limitSign.backgroundColor = .white
        limitSign.layer.cornerRadius = 11
        limitSign.layer.borderWidth = 2.5
        limitSign.layer.borderColor = UIColor(red: 238 / 255, green: 17 / 255, blue: 17 / 255, alpha: 1).cgColor
        limitSign.isHidden = true
        limitLabel.translatesAutoresizingMaskIntoConstraints = false
        limitLabel.font = UIFont.systemFont(ofSize: 9, weight: .heavy)
        limitLabel.textColor = .black
        limitSign.addSubview(limitLabel)
        let row = UIStackView(arrangedSubviews: [column, limitSign])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 6
        speedPanel.addSubview(row)
        view.addSubview(speedPanel)
        NSLayoutConstraint.activate([
            limitSign.widthAnchor.constraint(equalToConstant: 22),
            limitSign.heightAnchor.constraint(equalToConstant: 22),
            limitLabel.centerXAnchor.constraint(equalTo: limitSign.centerXAnchor),
            limitLabel.centerYAnchor.constraint(equalTo: limitSign.centerYAnchor),
            row.topAnchor.constraint(equalTo: speedPanel.topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: speedPanel.bottomAnchor, constant: -4),
            row.leadingAnchor.constraint(equalTo: speedPanel.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: speedPanel.trailingAnchor, constant: -8),
            // rechts in het veilige gebied: dat eindigt links van de kaartknoppen, dus het paneeltje staat in de hoek ernaast
            speedPanel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -6),
            speedPanel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6)
        ])
    }

    // Alleen tijdens het navigeren. Snelheid uit de eigen gps van de kaart; is die onbekend (negatief), dan die uit de app.
    func updateSpeed(_ s: CarState) {
        speedPanel.isHidden = !s.navigating
        guard s.navigating else { return }
        var kmh = s.speedKmh
        if let l = lastLocation, l.speed >= 0 { kmh = Int((l.speed * 3.6).rounded()) }
        kmh = max(0, kmh)
        let lim = s.limitKmh
        speedLabel.text = String(kmh)
        speedLabel.textColor = lim > 0 && kmh > lim + 4 ? UIColor(red: 1, green: 0.365, blue: 0.365, alpha: 1) : .white
        limitSign.isHidden = lim <= 0
        limitLabel.text = String(lim)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    // Rijstroken onder het afslagpaneel van CarPlay (links): de strook die je moet nemen in turquoise, de rest grijs
    var laneTop: NSLayoutConstraint?
    var laneUnder: NSLayoutConstraint?
    var laneBeside: NSLayoutConstraint?

    // Een melding van CarPlay (±103 punten hoog, onderaan) bedekt de plek onder het afslagpaneel: dan staan de rijstroken ernaast
    var alertUp = false { didSet { placeUnderCard(CarState.shared.text) } }

    // CarPlay geeft de maat van het afslagpaneel niet door: schat de onderrand uit de tekst (regels van ±17 tekens)
    func placeUnderCard(_ text: String) {
        var lines = 1, used = 0
        for w in text.split(separator: " ") {
            let n = w.count
            if used == 0 { used = n } else if used + 1 + n <= 17 { used += 1 + n } else { lines += 1; used = n }
        }
        lines = min(lines, 3)
        let under = view.safeAreaInsets.top + 6 + 33 + CGFloat(lines) * 21 - 2
        let beside = alertUp && under + 20 > view.bounds.height - 103
        (beside ? laneUnder : laneBeside)?.isActive = false
        (beside ? laneBeside : laneUnder)?.isActive = true
        laneTop?.constant = beside ? view.safeAreaInsets.top + 2 : under
    }

    func setupLanes() {
        lanePanel.axis = .horizontal
        lanePanel.spacing = 2
        lanePanel.isUserInteractionEnabled = false
        lanePanel.backgroundColor = UIColor(red: 0.063, green: 0.078, blue: 0.094, alpha: 0.94)
        lanePanel.layer.cornerRadius = 6
        lanePanel.isLayoutMarginsRelativeArrangement = true
        lanePanel.layoutMargins = UIEdgeInsets(top: 2, left: 3, bottom: 2, right: 3)
        // De strook ligt in de veilige marge; zonder dit telt iOS die marge bij de binnenrand op en schuift de inhoud naar rechts
        lanePanel.insetsLayoutMarginsFromSafeArea = false
        lanePanel.translatesAutoresizingMaskIntoConstraints = false
        lanePanel.isHidden = true
        view.addSubview(lanePanel)
        // Het afslagpaneel beslaat de linker veilige marge: de strook staat midden in die marge, net onder het paneel en boven de aankomstbalk.
        // Met vaste koppelingen aan de marge zelf, zodat de plek meeschuift zodra CarPlay het paneel toont of verbergt.
        let column = UILayoutGuide()
        view.addLayoutGuide(column)
        let top = lanePanel.topAnchor.constraint(equalTo: view.topAnchor, constant: 125)
        laneTop = top
        let under = lanePanel.centerXAnchor.constraint(equalTo: column.centerXAnchor)
        laneUnder = under
        laneBeside = lanePanel.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            column.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            under,
            top
        ])
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
    }

    func laneSymbol(_ angle: Double) -> String {
        if angle < -160 { return "arrow.uturn.left" }
        if angle < -60 { return "arrow.turn.up.left" }
        if angle < -15 { return "arrow.up.left" }
        if angle < 15 { return "arrow.up" }
        if angle < 60 { return "arrow.up.right" }
        if angle < 160 { return "arrow.turn.up.right" }
        return "arrow.uturn.right"
    }

    func updateLanes(_ s: CarState) {
        placeUnderCard(s.text)
        let code = s.navigating ? s.lanes : ""
        guard code != shownLaneCode else { return }
        shownLaneCode = code
        for v in lanePanel.arrangedSubviews {
            lanePanel.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        let parts = code.split(separator: ";")
        lanePanel.isHidden = parts.count < 2
        guard parts.count >= 2 else { return }
        for part in parts {
            let halves = part.split(separator: ">", omittingEmptySubsequences: false)
            var angles = (halves.first ?? "").split(separator: "/").compactMap { Double($0) }
            let follow: Double? = halves.count > 1 ? Double(halves[1]) : nil
            if angles.isEmpty { angles = [follow ?? 0] }
            if let f = follow, !angles.contains(f) { angles.append(f) }
            angles.sort()
            // Eén vakje per rijstrook met al zijn richtingen (bijv. rechtdoor én rechtsaf), net als op de telefoon
            let lane = UIStackView()
            lane.axis = .horizontal
            lane.spacing = 0
            lane.alignment = .center
            lane.isLayoutMarginsRelativeArrangement = true
            lane.layoutMargins = UIEdgeInsets(top: 1, left: 1, bottom: 1, right: 1)
            lane.insetsLayoutMarginsFromSafeArea = false
            lane.layer.cornerRadius = 4
            lane.backgroundColor = follow != nil ? sluipAccent.withAlphaComponent(0.22) : UIColor(white: 1, alpha: 0.06)
            let size: CGFloat = angles.count > 1 ? 8 : 10
            let config = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
            for angle in angles.prefix(3) {
                let icon = UIImageView(image: UIImage(systemName: laneSymbol(angle), withConfiguration: config))
                icon.tintColor = follow == nil ? UIColor(white: 1, alpha: 0.4) : (angle == follow ? sluipAccent : UIColor(white: 1, alpha: 0.28))
                icon.contentMode = .center
                icon.translatesAutoresizingMaskIntoConstraints = false
                icon.widthAnchor.constraint(equalToConstant: size + 3).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 14).isActive = true
                lane.addArrangedSubview(icon)
            }
            lanePanel.addArrangedSubview(lane)
        }
    }

    // Geen bereik toen de kaartstijl geladen werd: opnieuw proberen, anders blijft de kaart leeg
    func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
        NSLog("SLUIPTEST kaart laden mislukt: %@", error.localizedDescription)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self = self, !self.styleReady else { return }
            self.map.styleURL = CarMapViewController.styleURL(dark: self.dark)
            self.map.reloadStyle(nil)
        }
    }

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        let src = MLNShapeSource(identifier: "sluip-route", shape: nil, options: nil)
        style.addSource(src)
        let casing = MLNLineStyleLayer(identifier: "sluip-route-rand", source: src)
        casing.lineColor = NSExpression(forConstantValue: UIColor(red: 0.024, green: 0.251, blue: 0.227, alpha: 1))
        casing.lineWidth = NSExpression(forConstantValue: 16)
        casing.lineCap = NSExpression(forConstantValue: "round")
        casing.lineJoin = NSExpression(forConstantValue: "round")
        let line = MLNLineStyleLayer(identifier: "sluip-route", source: src)
        line.lineColor = NSExpression(forConstantValue: sluipAccent)
        line.lineWidth = NSExpression(forConstantValue: 11)
        line.lineCap = NSExpression(forConstantValue: "round")
        line.lineJoin = NSExpression(forConstantValue: "round")
        // Boven alle wegen en gebouwen, onder de straatnamen
        if let top = style.layers.last(where: { !($0 is MLNSymbolStyleLayer) }) {
            style.insertLayer(casing, above: top)
            style.insertLayer(line, above: casing)
        } else {
            style.addLayer(casing)
            style.addLayer(line)
        }
        styleReady = true
        shownWeg = -1
        wegVisible = false
        wegBack = []
        shownRoute = -1
        shownFlow = ""
        update(state: CarState.shared)
    }

    // Het pijltje is een gewone laag boven de kaart in plaats van een kaartmarkering: in de auto werd de markering
    // tijdens de rit niet meer getekend. Bij elk getekend kaartbeeld zetten we hem op de plek van je positie.
    let meView = UIView(frame: CGRect(x: 0, y: 0, width: 34, height: 34))
    func setupMe() {
        meView.layer.cornerRadius = 17
        meView.layer.borderWidth = 3
        meView.layer.borderColor = UIColor.white.cgColor
        meView.backgroundColor = sluipAccent
        meView.layer.shadowColor = UIColor.black.cgColor
        meView.layer.shadowOpacity = 0.5
        meView.layer.shadowRadius = 4
        meView.layer.shadowOffset = CGSize(width: 0, height: 2)
        let arrow = UIImageView(image: UIImage(systemName: "location.north.fill"))
        arrow.tintColor = UIColor(red: 0.012, green: 0.129, blue: 0.114, alpha: 1)
        arrow.contentMode = .scaleAspectFit
        arrow.frame = meView.bounds.insetBy(dx: 8, dy: 8)
        meView.addSubview(arrow)
        meView.isUserInteractionEnabled = false
        meView.isHidden = true
        view.addSubview(meView)
    }

    func showMe() {
        meAdded = true
        placeMe()
    }

    func placeMe() {
        guard meAdded, map != nil else { return }
        let pt = map.convert(me.coordinate, toPointTo: view)
        guard pt.x.isFinite, pt.y.isFinite else { meView.isHidden = true; return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        meView.center = pt
        CATransaction.commit()
        meView.isHidden = !view.bounds.insetBy(dx: -20, dy: -20).contains(pt)
        // Kijkt de kaart niet in de rijrichting (vrij rondkijken), dan draait het pijltje zelf mee
        let turn = (CarState.shared.heading - map.direction) * .pi / 180
        meView.transform = CarState.shared.navigating && follow ? .identity : CGAffineTransform(rotationAngle: turn)
    }

    func mapViewDidFinishRenderingFrame(_ mapView: MLNMapView, fullyRendered: Bool) { placeMe() }
    func mapViewRegionIsChanging(_ mapView: MLNMapView) { placeMe() }

    func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
        if let mark = annotation as? SluipMark {
            let id = "mark-" + mark.kind
            if let v = mapView.dequeueReusableAnnotationView(withIdentifier: id) { return v }
            let v = MLNAnnotationView(reuseIdentifier: id)
            v.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
            v.layer.cornerRadius = 13
            v.backgroundColor = .white
            let (symbol, color): (String, UIColor) = mark.kind == "cam" ? ("camera.fill", UIColor(red: 0.88, green: 0.21, blue: 0.23, alpha: 1))
                : mark.kind == "pol" ? ("shield.fill", UIColor(red: 0.18, green: 0.42, blue: 1, alpha: 1))
                : mark.kind == "werk" ? ("wrench.and.screwdriver.fill", UIColor(red: 0.051, green: 0.58, blue: 0.533, alpha: 1))
                : ("exclamationmark.triangle.fill", UIColor(red: 0.051, green: 0.58, blue: 0.533, alpha: 1))
            v.layer.borderWidth = 2
            v.layer.borderColor = color.cgColor
            let icon = UIImageView(image: UIImage(systemName: symbol))
            icon.tintColor = color
            icon.contentMode = .scaleAspectFit
            icon.frame = v.bounds.insetBy(dx: 6, dy: 6)
            v.addSubview(icon)
            return v
        }
        let id = "me"
        if let v = mapView.dequeueReusableAnnotationView(withIdentifier: id) { return v }
        let v = MLNAnnotationView(reuseIdentifier: id)
        v.frame = CGRect(x: 0, y: 0, width: 34, height: 34)
        v.layer.cornerRadius = 17
        v.layer.borderWidth = 3
        v.layer.borderColor = UIColor.white.cgColor
        v.backgroundColor = sluipAccent
        let arrow = UIImageView(image: UIImage(systemName: "location.north.fill"))
        arrow.tintColor = UIColor(red: 0.012, green: 0.129, blue: 0.114, alpha: 1)
        arrow.contentMode = .scaleAspectFit
        arrow.frame = v.bounds.insetBy(dx: 8, dy: 8)
        v.addSubview(arrow)
        return v
    }

    func update(state s: CarState) {
        updateLanes(s)
        guard map != nil else { return }
        updateSpeed(s)
        if styleReady, shownRoute != s.routeVersion, let src = map.style?.source(withIdentifier: "sluip-route") as? MLNShapeSource {
            if s.route.count > 1 {
                var coords = s.route
                src.shape = MLNPolylineFeature(coordinates: &coords, count: UInt(coords.count))
            } else {
                src.shape = nil
            }
            shownRoute = s.routeVersion
            // Voorbeeld bij het kiezen van een route: de hele route in beeld
            if s.preview, !s.navigating, s.route.count > 1 {
                follow = false
                // Plat van boven en met het noorden boven, zodat de hele route past (na een rit stond de kaart nog schuin)
                var south = 90.0, north = -90.0, west = 180.0, east = -180.0
                for c in s.route {
                    south = min(south, c.latitude); north = max(north, c.latitude)
                    west = min(west, c.longitude); east = max(east, c.longitude)
                }
                let bounds = MLNCoordinateBounds(sw: CLLocationCoordinate2D(latitude: south, longitude: west),
                                                 ne: CLLocationCoordinate2D(latitude: north, longitude: east))
                let flat = map.camera
                flat.pitch = 0
                flat.heading = 0
                let cam = map.camera(flat, fitting: bounds, edgePadding: UIEdgeInsets(top: 34, left: 34, bottom: 34, right: 34))
                cam.pitch = 0
                cam.heading = 0
                map.setCamera(cam, withDuration: 0.6, animationTimingFunction: CAMediaTimingFunction(name: .easeInEaseOut))
            }
        }
        // Verkeer op de wegen: alleen waar het langzamer gaat (oranje/rood). Groen op elke straat maakte het autoscherm onrustig.
        if styleReady, shownFlow != s.flowKey, let style = map.style {
            shownFlow = s.flowKey
            showWeg(false)     // hieronder komt het wegbeeld terug, dan met de nieuwe verkeerslaag verborgen
            if let old = style.layer(withIdentifier: "sluip-verkeer") { style.removeLayer(old) }
            if let old = style.source(withIdentifier: "sluip-verkeer") { style.removeSource(old) }
            if !s.flowKey.isEmpty, let key = s.flowKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
                let src = MLNRasterTileSource(identifier: "sluip-verkeer",
                                              tileURLTemplates: ["https://api.tomtom.com/traffic/map/4/tile/flow/relative-delay/{z}/{x}/{y}.png?key=" + key],
                                              options: [.tileSize: 256])
                style.addSource(src)
                let layer = MLNRasterStyleLayer(identifier: "sluip-verkeer", source: src)
                if let route = style.layer(withIdentifier: "sluip-route-rand") { style.insertLayer(layer, below: route) } else { style.addLayer(layer) }
            }
        }
        updateWeg(s)
        if shownMarks != s.marksVersion {
            shownMarks = s.marksVersion
            if !markItems.isEmpty { map.removeAnnotations(markItems) }
            markItems = s.marks.map { m in
                let a = SluipMark()
                a.kind = m.0
                a.coordinate = m.1
                return a
            }
            if !markItems.isEmpty { map.addAnnotations(markItems) }
        }
        guard let p = lastLocation?.coordinate ?? s.position else { return }
        // Tijdens de rit met volgen aan beweegt tick() het pijltje en de kaart per beeldje.
        // Loopt die klok niet (meer dan een halve seconde geen beeldje), dan valt de kaart terug op de oude manier.
        if s.navigating && follow && CACurrentMediaTime() - lastTick < 0.5 { return }
        if s.navigating && follow {
            if ticker == nil { startTicker() }
            me.coordinate = p
            showMe()
            shownCoord = nil
            shownHeading = s.heading
            map.setCamera(driveCamera(p, s), withDuration: 0.5, animationTimingFunction: CAMediaTimingFunction(name: .linear), edgePadding: drivePadding(s), completionHandler: nil)
            return
        }
        me.coordinate = p
        showMe()
        if follow {
            shownHeading = 0
            let cam = MLNMapCamera(lookingAtCenter: p, altitude: altitude * 5.5, pitch: 0, heading: 0)
            map.setCamera(cam, withDuration: 0.5, animationTimingFunction: CAMediaTimingFunction(name: .linear), edgePadding: .zero, completionHandler: nil)
        }
    }

    // Volgen loslaten. Tijdens de rit staat de auto onder het midden; eerst rechtzetten, anders springt de kaart bij het schuiven weg.
    func letGo() {
        guard map != nil, follow else { return }
        follow = false
        let mid = map.convert(CGPoint(x: map.bounds.midX, y: map.bounds.midY), toCoordinateFrom: map)
        let cam = map.camera
        cam.centerCoordinate = mid
        map.setCamera(cam, withDuration: 0, animationTimingFunction: nil, edgePadding: .zero, completionHandler: nil)
    }

    func pan(by offset: CGPoint) {
        guard map != nil else { return }
        letGo()
        // Rekenen vanaf waar het midden van de kaart echt staat, ook als er nog een marge geldt
        let c = map.convert(map.centerCoordinate, toPointTo: map)
        #if targetEnvironment(simulator)
        let mid = CGPoint(x: map.bounds.midX, y: map.bounds.midY), spot = map.convert(mid, toCoordinateFrom: map)
        defer {
            let now = map.convert(spot, toPointTo: map)
            NSLog("SLUIPTEST kaart schoof %.1f %.1f, gevraagd %.1f %.1f", now.x - mid.x, now.y - mid.y, offset.x, offset.y)
        }
        #endif
        map.setCenter(map.convert(CGPoint(x: c.x - offset.x, y: c.y - offset.y), toCoordinateFrom: map), animated: false)
    }

    // ---- wegbeeld met rijstroken: de webapp rekent de weg uit, hier wordt hij getekend ----

    // Plek op de lijn over de rijstrook en de richting van de weg daar; nil als de auto er te ver vanaf is
    func snap(_ c: CLLocationCoordinate2D, _ s: CarState) -> (CLLocationCoordinate2D, Double)? {
        let p = s.wegPath
        guard p.count > 2 else { return nil }
        let ky = 111_320.0, kx = ky * cos(c.latitude * .pi / 180)
        func xy(_ q: CLLocationCoordinate2D) -> (Double, Double) { ((q.longitude - c.longitude) * kx, (q.latitude - c.latitude) * ky) }
        func best(_ r: Range<Int>, _ heading: Double?) -> (Double, Int, Double, Double)? {
            var b: (Double, Int, Double, Double)?
            for i in r {
                let a = xy(p[i]), e = xy(p[i + 1])
                let dx = e.0 - a.0, dy = e.1 - a.1, l = max(dx * dx + dy * dy, 0.01)
                if let h = heading {
                    let turn = (atan2(dx, dy) * 180 / .pi - h + 900).truncatingRemainder(dividingBy: 360) - 180
                    if abs(turn) > 60 { continue }
                }
                let t = min(max(-(a.0 * dx + a.1 * dy) / l, 0), 1)
                let x = a.0 + dx * t, y = a.1 + dy * t, d = (x * x + y * y).squareRoot()
                if b == nil || d < b!.0 { b = (d, i, x, y) }
            }
            return b
        }
        // Eerst vlak bij de vorige plek zoeken, anders overal in dezelfde rijrichting
        let n = p.count - 1, lo = min(max(wegIndex - 6, 0), n - 1)
        var b = best(lo..<min(n, lo + 30), nil)
        if b == nil || b!.0 > 12 { b = best(0..<n, s.heading) ?? b }
        guard let f = b, f.0 <= 35 else { return nil }
        wegIndex = f.1
        let q = xy(p[min(n, f.1 + 2)])
        let here = CLLocationCoordinate2D(latitude: c.latitude + f.3 / ky, longitude: c.longitude + f.2 / kx)
        return (here, (atan2(q.0 - f.2, q.1 - f.3) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360))
    }

    func updateWeg(_ s: CarState) {
        guard styleReady, let style = map.style else { return }
        if shownWeg != s.wegVersion, let shape = s.wegShape {
            shownWeg = s.wegVersion
            wegIndex = 0
            drawWeg(shape, style, s.wegPath.first?.latitude ?? 52)
        }
        // Alleen tonen als de auto de laatste 3 seconden op de lijn lag; anders is de gewone kaart eerlijker
        showWeg(s.wegOn && s.navigating && follow && s.wegShape != nil && CACurrentMediaTime() - wegSnapT < 3)
    }

    func drawWeg(_ shape: MLNShape, _ style: MLNStyle, _ lat: Double) {
        for f in (shape as? MLNShapeCollectionFeature)?.shapes ?? [] {
            if let name = (f as? MLNFeature)?.attribute(forKey: "i") as? String, style.image(forName: name) == nil { style.setImage(CarMapViewController.arrow(name), forName: name) }
        }
        // Breedte in echte meters op elk zoomniveau
        func meters(_ w: Any) -> NSExpression {
            func k(_ z: Double) -> Double { 512 * pow(2, z) / (40_075_016.7 * cos(lat * .pi / 180)) }
            return NSExpression(mglJSONObject: ["interpolate", ["exponential", 2], ["zoom"], 13, ["*", w, k(13)], 22, ["*", w, k(22)]] as [Any])
        }
        if let src = style.source(withIdentifier: "sluip-weg") as? MLNShapeSource { src.shape = shape; return }
        let src = MLNShapeSource(identifier: "sluip-weg", shape: shape, options: [.maximumZoomLevel: 15, .buffer: 64, .simplificationTolerance: 0.05])
        style.addSource(src)
        func hex(_ v: Int) -> UIColor { UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        // De weg waar je op rijdt (m = 1) valt op, alle andere wegen zijn rustiger
        func own(_ a: NSExpression, _ b: NSExpression) -> NSExpression {
            NSExpression(forConditional: NSPredicate(format: "m == 1"), trueExpression: a, falseExpression: b)
        }
        func own(_ a: Int, _ b: Int) -> NSExpression { own(NSExpression(forConstantValue: hex(a)), NSExpression(forConstantValue: hex(b))) }
        let white = NSExpression(forConstantValue: UIColor.white)
        let calm = dark ? 0.38 : 0.75, strength = own(NSExpression(forConstantValue: 1), NSExpression(forConstantValue: calm))
        let asphalt = dark ? own(0x4a5464, 0x262e3a) : own(0x4b525d, 0xa3aab4)
        let other = NSExpression(forConstantValue: hex(dark ? 0x262e3a : 0xa3aab4)), accent = NSExpression(forConstantValue: sluipAccent)
        func fixed(_ v: Double) -> NSExpression { NSExpression(forConstantValue: v) }
        var above = style.layer(withIdentifier: "sluip-route")
        func add(_ l: MLNVectorStyleLayer, _ kind: String) {
            l.predicate = NSPredicate(format: "k == %@", kind)
            l.isVisible = false
            if let a = above { style.insertLayer(l, above: a) } else { style.addLayer(l) }
            above = l
        }
        func line(_ id: String, _ kind: String, _ color: NSExpression, _ w: Any, round: Bool = false, opacity: NSExpression? = nil) {
            let l = MLNLineStyleLayer(identifier: "sluip-weg-" + id, source: src)
            l.lineColor = color
            l.lineWidth = meters(w)
            l.lineCap = NSExpression(forConstantValue: round ? "round" : "butt")
            l.lineJoin = NSExpression(forConstantValue: "round")
            if let o = opacity { l.lineOpacity = o }
            add(l, kind)
        }
        func fill(_ kind: String, _ color: NSExpression, opacity: NSExpression? = nil) {
            let l = MLNFillStyleLayer(identifier: "sluip-weg-" + kind, source: src)
            l.fillColor = color
            if let o = opacity { l.fillOpacity = o }
            add(l, kind)
        }
        func block(_ kind: String, _ color: UIColor) {
            let l = MLNFillExtrusionStyleLayer(identifier: "sluip-weg-" + kind, source: src)
            l.fillExtrusionColor = NSExpression(forConstantValue: color)
            l.fillExtrusionHeight = NSExpression(forKeyPath: "h")
            l.fillExtrusionBase = NSExpression(forKeyPath: "b")
            l.fillExtrusionOpacity = NSExpression(forConstantValue: 0.93)
            l.fillExtrusionHasVerticalGradient = NSExpression(forConstantValue: false)
            add(l, kind)
        }
        // Zelfde volgorde en kleuren als wegLayers en WC in index.html
        let w: [Any] = ["get", "w"]
        line("bUn", "bUn", other, w, round: true)
        line("mUn", "mUn", white, 0.16, opacity: fixed(calm))
        fill("verge", dark ? own(0x363f4c, 0x212833) : own(0x6a717c, 0xb4bac2))
        fill("edge", white, opacity: strength)
        line("joint", "joint", asphalt, w, round: true)
        fill("asph", asphalt)
        line("lane", "lane", accent, w, opacity: fixed(0.5))
        line("dash", "dash", white, 0.2, opacity: strength)
        let arrows = MLNSymbolStyleLayer(identifier: "sluip-weg-arr", source: src)
        arrows.iconImageName = NSExpression(forKeyPath: "i")
        arrows.iconRotation = NSExpression(forKeyPath: "r")
        arrows.iconRotationAlignment = NSExpression(forConstantValue: "map")
        arrows.iconPitchAlignment = NSExpression(forConstantValue: "map")
        arrows.iconAllowsOverlap = NSExpression(forConstantValue: true)
        arrows.iconIgnoresPlacement = NSExpression(forConstantValue: true)
        arrows.iconScale = meters(6.5 / 220)
        arrows.iconOpacity = strength
        add(arrows, "arr")
        line("gloed", "route", accent, 5.2, round: true, opacity: fixed(dark ? 0.22 : 0.18))
        line("rand", "route", NSExpression(forConstantValue: hex(dark ? 0x04302b : 0x04443d)), 3.1, round: true)
        line("route", "route", NSExpression(forConstantValue: hex(0x19d3bd)), 2.7, round: true)
        // pijltjes op de lijn: welke kant je op rijdt
        style.setImage(CarMapViewController.chevron(), forName: "wg-chev")
        let chevrons = MLNSymbolStyleLayer(identifier: "sluip-weg-chev", source: src)
        chevrons.symbolPlacement = NSExpression(forConstantValue: "line")
        chevrons.symbolSpacing = NSExpression(forConstantValue: 70)
        chevrons.iconImageName = NSExpression(forConstantValue: "wg-chev")
        chevrons.iconRotationAlignment = NSExpression(forConstantValue: "map")
        chevrons.iconPitchAlignment = NSExpression(forConstantValue: "map")
        chevrons.iconAllowsOverlap = NSExpression(forConstantValue: true)
        chevrons.iconIgnoresPlacement = NSExpression(forConstantValue: true)
        chevrons.iconScale = meters(2.1 / 96)
        add(chevrons, "route")
        block("deck", hex(dark ? 0x3a4452 : 0xc9ced5))
        block("top", hex(dark ? 0x2f3845 : 0xa3aab4))
        block("mark", .white)
        if wegVisible { wegVisible = false; wegBack.forEach { $0() }; wegBack = [] }
        NSLog("SLUIPTEST wegbeeld getekend")
    }

    static func chevron() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 300, height: 96), format: format).image { ctx in
            let g = ctx.cgContext
            g.scaleBy(x: 3, y: 1)
            g.setStrokeColor(UIColor(red: 0.016, green: 0.2, blue: 0.18, alpha: 1).cgColor)
            g.setLineWidth(18)
            g.setLineCap(.round)
            g.setLineJoin(.round)
            g.move(to: CGPoint(x: 25, y: 20))
            g.addLine(to: CGPoint(x: 70, y: 48))
            g.addLine(to: CGPoint(x: 25, y: 76))
            g.strokePath()
        }
    }

    // Pijl op het wegdek; zelfde vorm als arrowImg in index.html
    static func arrow(_ name: String) -> UIImage {
        let angles: [String: Double] = ["through": 0, "slight_right": 35, "right": 80, "sharp_right": 120, "slight_left": -35, "left": -80, "sharp_left": -120,
                                         "merge_to_left": -30, "merge_to_right": 30, "reverse": -170]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 96, height: 220), format: format).image { ctx in
            let g = ctx.cgContext
            g.setStrokeColor(UIColor.white.cgColor)
            g.setFillColor(UIColor.white.cgColor)
            g.setLineWidth(13)
            g.setLineJoin(.round)
            for key in name.dropFirst(3).split(separator: "+").map(String.init) {
                let a = (angles[key] ?? 0) * .pi / 180, straight = key == "through"
                let y = straight ? 70.0 : 120.0, len = straight ? 0.0 : 46.0
                let tip = CGPoint(x: 48 + sin(a) * len, y: y - cos(a) * len)
                g.move(to: CGPoint(x: 48, y: 214))
                g.addLine(to: CGPoint(x: 48, y: y))
                g.addLine(to: tip)
                g.strokePath()
                g.saveGState()
                g.translateBy(x: tip.x, y: tip.y)
                g.rotate(by: a)
                g.move(to: CGPoint(x: 0, y: -58))
                g.addLine(to: CGPoint(x: 24, y: 4))
                g.addLine(to: CGPoint(x: -24, y: 4))
                g.fillPath()
                g.restoreGState()
            }
        }
    }

    func showWeg(_ on: Bool) {
        guard on != wegVisible, styleReady, let style = map?.style else { return }
        wegVisible = on
        for l in style.layers where l.identifier.hasPrefix("sluip-weg-") { l.isVisible = on }
        if !on {
            wegBack.forEach { $0() }
            wegBack = []
            return
        }
        // Tijdelijk een andere waarde; de oude komt terug bij de gewone kaart
        func put<L: AnyObject>(_ l: L, _ key: ReferenceWritableKeyPath<L, NSExpression?>, _ value: Any) {
            let was = l[keyPath: key]
            l[keyPath: key] = value as? NSExpression ?? NSExpression(forConstantValue: value)
            wegBack.append { l[keyPath: key] = was }
        }
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        let water = dark ? rgb(23, 48, 74) : rgb(169, 211, 240)
        // De gewone wegen, routelijn, verkeer en wegnummers verbergen; straatnamen klein en recht, water en gebouwen rustig
        for l in style.layers where !l.identifier.hasPrefix("sluip-weg-") {
            let kind = (l as? MLNVectorStyleLayer)?.sourceLayerIdentifier ?? "", id = l.identifier
            let sym = l as? MLNSymbolStyleLayer
            if kind == "transportation" || id.hasPrefix("sluip-") || (sym != nil && (kind.hasPrefix("water") || ["shield", "motorway", "major"].contains { id.contains($0) })) {
                if l.isVisible { l.isVisible = false; wegBack.append { l.isVisible = true } }
            } else if let t = sym, kind == "transportation_name" {
                put(t, \.textPitchAlignment, "viewport")
                put(t, \.textRotationAlignment, "viewport")
                put(t, \.textFontSize, 12)
                put(t, \.textTransform, "none")
                put(t, \.textPadding, 26)
                put(t, \.symbolSpacing, 700)
                put(t, \.textColor, dark ? rgb(182, 195, 212) : rgb(74, 83, 96))
                put(t, \.textHaloColor, dark ? rgb(13, 20, 32) : UIColor.white)
            } else if kind == "water", let f = l as? MLNFillStyleLayer {
                put(f, \.fillColor, water)
            } else if kind == "waterway", let f = l as? MLNLineStyleLayer {
                put(f, \.lineColor, water)
            } else if kind == "building", let f = l as? MLNFillExtrusionStyleLayer {
                put(f, \.fillExtrusionHeight, NSExpression(mglJSONObject: ["*", 0.3, ["coalesce", ["get", "render_height"], 6]] as [Any]))
                put(f, \.fillExtrusionColor, dark ? rgb(34, 44, 59) : rgb(230, 226, 218))
            }
        }
        NSLog("SLUIPTEST wegbeeld aan")
    }

    func zoom(by factor: Double) {
        guard map != nil else { return }
        if follow {
            altitude = min(max(altitude * factor, 110), 25000)
            update(state: CarState.shared)
        } else {
            map.setZoomLevel(map.zoomLevel + (factor < 1 ? 1 : -1), animated: true)
        }
    }
}

// Het CarPlay-scherm: kaartsjabloon met afslagaanwijzingen en aankomsttijd.
class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPMapTemplateDelegate, CPSearchTemplateDelegate {
    var interfaceController: CPInterfaceController?
    var carWindow: CPWindow?
    var mapTemplate: CPMapTemplate?
    var mapVC: CarMapViewController?
    var session: CPNavigationSession?
    var trip: CPTrip?
    var maneuver: CPManeuver?
    var lastKey = ""
    var lastTrip = -1
    var searchWork: DispatchWorkItem?
    var barState = ""
    var freeButtons: [CPMapButton] = []
    var navButtons: [CPMapButton] = []
    var panning = false
    var searchDone: (([CPListItem]) -> Void)?
    var searchQuery = ""
    var previewTrip: CPTrip?
    var searchMode = "zoek"      // zoek: bestemming, stop: tussenstop, ai: vertel je route
    var aiText = ""
    var shownLanes = ""

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        self.interfaceController = interfaceController
        carWindow = window
        let vc = CarMapViewController()
        mapVC = vc
        window.rootViewController = vc
        // Draait de webapp nog niet op het iPhone-scherm, dan laden we hem hier onzichtbaar achter de kaart
        let web = SluipWeb.shared
        if web.viewIfLoaded?.window == nil && web.parent == nil {
            vc.loadViewIfNeeded()
            vc.addChild(web)
            web.view.frame = vc.view.bounds
            web.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            vc.view.insertSubview(web.view, at: 0)
            web.didMove(toParent: vc)
        }
        let template = CPMapTemplate()
        mapTemplate = template
        template.mapDelegate = self
        template.automaticallyHidesNavigationBar = false
        template.guidanceBackgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.09, alpha: 1)
        // Het vak met de aankomsttijd is doorzichtig: op de lichte dagkaart is witte tekst slecht te lezen
        template.tripEstimateStyle = vc.dark ? .dark : .light
        vc.onDark = { [weak template] dark in template?.tripEstimateStyle = dark ? .dark : .light }
        func button(_ symbol: String, _ action: @escaping () -> Void) -> CPMapButton {
            let b = CPMapButton { _ in action() }
            b.image = UIImage(systemName: symbol)
            return b
        }
        let basis = [
            button("location.fill") { [weak self] in self?.mapVC?.follow = true; self?.refresh() },
            button("plus") { [weak self] in self?.mapVC?.zoom(by: 0.6) },
            button("minus") { [weak self] in self?.mapVC?.zoom(by: 1.6) }
        ]
        // CarPlay staat vier knoppen toe: tijdens de rit wisselt de vierde tussen wegbeeld en gewone kaart (verschuiven staat dan ook onder Meer)
        freeButtons = basis + [button("arrow.up.and.down.and.arrow.left.and.right") { [weak self] in self?.mapTemplate?.showPanningInterface(animated: true) }]
        navButtons = basis + [button("road.lanes") { CarState.shared.js("weg") }]
        template.mapButtons = freeButtons
        interfaceController.setRootTemplate(template, animated: false) { _, _ in }
        CarState.shared.onChange = { [weak self] in self?.refresh() }
        CarState.shared.onResults = { [weak self] q in self?.deliverResults(q) }
        CarState.shared.onOptions = { [weak self] in self?.showOptions() }
        CarState.shared.onAlert = { [weak self] t, sub, kind in self?.showAlert(t, sub, kind) }
        CarState.shared.onList = { [weak self] in self?.showList() }
        CarState.shared.onNote = { [weak self] t in self?.showNote(t) }
        refresh()
        // Routekeuze die al klaarstond (bijvoorbeeld via de Thuis-knop op het dashboard voordat dit scherm er was)
        if CarState.shared.preview, !CarState.shared.options.isEmpty { showOptions() }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        CarState.shared.onChange = nil
        session = nil
        trip = nil
        maneuver = nil
        barState = ""
        previewTrip = nil
        CarState.shared.onResults = nil
        CarState.shared.onOptions = nil
        CarState.shared.onAlert = nil
        CarState.shared.onList = nil
        CarState.shared.onNote = nil
        self.interfaceController = nil
        carWindow = nil
        mapVC = nil
        mapTemplate = nil
    }

    // Kaart verslepen: met de vinger, of met de pijlen in de versleepstand
    func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        NSLog("SLUIPTEST schuiven begint, wegbeeld %@", mapVC?.wegVisible == true ? "aan" : "uit")
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didUpdatePanGestureWithTranslation translation: CGPoint, velocity: CGPoint) {
        // CarPlay geeft per melding het stukje sinds de vorige melding, niet het totaal sinds het begin van het gebaar
        NSLog("SLUIPTEST schuiven %.1f %.1f snelheid %.0f %.0f", translation.x, translation.y, velocity.x, velocity.y)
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
        mapVC?.letGo()
        panning = true
        refresh()
    }

    func mapTemplateDidDismissPanningInterface(_ mapTemplate: CPMapTemplate) {
        panning = false
        refresh()
    }

    func searchTemplateSearchButtonPressed(_ searchTemplate: CPSearchTemplate) {
        if searchMode == "ai", !aiText.isEmpty {
            CarState.shared.js("ai", aiText)
            popRoot()
        }
    }

    // Menu met extra functies; welke er staan hangt af van wat je aan het doen bent
    func showMenu() {
        let s = CarState.shared
        var rows: [(String, String, () -> Void)] = []
        let stop: (String, String, () -> Void) = ("Tussenstop toevoegen", "Kies een plek of zoek", { [weak self] in self?.showPlaces(stop: true) })
        let fuel: (String, String, () -> Void) = ("Tankstation langs de route", "Als tussenstop toevoegen", { CarState.shared.js("stations", "fuel") })
        let ev: (String, String, () -> Void) = ("Laadpaal langs de route", "Als tussenstop toevoegen", { CarState.shared.js("stations", "ev") })
        let settings: (String, String, () -> Void) = ("Instellingen", "Spraak, verkeer, flitsers, vermijden", { CarState.shared.js("settings") })
        if s.navigating {
            rows = [stop, fuel, ev, ("Kaart verschuiven", "Met pijlen rondkijken", { [weak self] in
                self?.popRoot { self?.mapTemplate?.showPanningInterface(animated: true) }
            }), settings]
        } else if previewTrip != nil {
            rows = [stop, ("Vertrektijd", "Reistijd per vertrektijd en een herinnering", { CarState.shared.js("depart") }), fuel, ev]
        } else {
            rows = [("Vertel je route", "Bijvoorbeeld: naar Antwerpen via Breda zonder tol", { [weak self] in
                self?.searchMode = "ai"
                self?.aiText = ""
                let search = CPSearchTemplate()
                search.delegate = self
                self?.interfaceController?.pushTemplate(search, animated: true) { _, _ in }
            }), settings]
        }
        let items: [CPListItem] = rows.map { row in
            let item = CPListItem(text: row.0, detailText: row.1)
            item.handler = { _, done in
                row.2()
                done()
            }
            return item
        }
        interfaceController?.pushTemplate(CPListTemplate(title: "Meer", sections: [CPListSection(items: items)]), animated: true) { _, _ in }
    }

    // Keuzelijst uit de app: tankstations, vertrektijden of instellingen
    func showList() {
        let s = CarState.shared
        let cmd = s.listCmd
        let items: [CPListItem] = s.listItems.enumerated().map { i, p in
            let item = CPListItem(text: p.0, detailText: p.1)
            item.handler = { [weak self] _, done in
                CarState.shared.js(cmd, i)
                if cmd != "toggle" { self?.popRoot() }     // instellingen blijven open; de app stuurt de bijgewerkte lijst
                done()
            }
            return item
        }
        if let top = interfaceController?.topTemplate as? CPListTemplate, top.title == s.listTitle {
            top.updateSections([CPListSection(items: items)])
        } else {
            interfaceController?.pushTemplate(CPListTemplate(title: s.listTitle, sections: [CPListSection(items: items)]), animated: true) { _, _ in }
        }
    }

    // Kort bericht uit de app, verdwijnt vanzelf
    func showNote(_ text: String) {
        NSLog("SLUIPTEST note ic=%@ presented=%@", interfaceController == nil ? "nee" : "ja", String(describing: interfaceController?.presentedTemplate))
        guard let ic = interfaceController, !text.isEmpty, ic.presentedTemplate == nil else { return }
        let alert = CPAlertTemplate(titleVariants: [text], actions: [CPAlertAction(title: "OK", style: .default) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true) { _, _ in }
        }])
        ic.presentTemplate(alert, animated: true) { _, _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.interfaceController?.presentedTemplate === alert {
                self?.interfaceController?.dismissTemplate(animated: true) { _, _ in }
            }
        }
    }

    // Terug naar de kaart; alleen als er iets bovenop ligt (anders geeft CarPlay een fout)
    func popRoot(animated: Bool = true, then: (() -> Void)? = nil) {
        guard let ic = interfaceController, ic.templates.count > 1 else { then?(); return }
        ic.popToRootTemplate(animated: animated) { _, _ in then?() }
    }

    // Routekeuze: de routes uit de app als voorbeeld, met Start
    func showOptions() {
        let s = CarState.shared
        guard let mapTemplate = mapTemplate, !s.navigating, !s.options.isEmpty else { return }
        popRoot(animated: false)
        let zero = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let origin = MKMapItem(placemark: MKPlacemark(coordinate: s.position ?? s.route.first ?? zero))
        let destination = MKMapItem(placemark: MKPlacemark(coordinate: s.optionsCoord ?? s.route.last ?? zero))
        destination.name = s.optionsDest
        var choices: [CPRouteChoice] = []
        for (i, o) in s.options.enumerated() {
            let c = CPRouteChoice(summaryVariants: [o.0], additionalInformationVariants: [o.1], selectionSummaryVariants: [o.1])
            c.userInfo = i
            choices.append(c)
        }
        let trip = CPTrip(origin: origin, destination: destination, routeChoices: choices)
        previewTrip = trip
        let text = CPTripPreviewTextConfiguration(startButtonTitle: "Start", additionalRoutesButtonTitle: "Meer routes", overviewButtonTitle: "Overzicht")
        mapTemplate.showTripPreviews([trip], textConfiguration: text)
        refresh()
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, selectedPreviewFor trip: CPTrip, using routeChoice: CPRouteChoice) {
        if let i = routeChoice.userInfo as? Int { CarState.shared.js("select", i) }
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, startedTrip trip: CPTrip, using routeChoice: CPRouteChoice) {
        mapTemplate.hideTripPreviews()
        previewTrip = nil
        mapVC?.follow = true
        CarState.shared.js("start", (routeChoice.userInfo as? Int) ?? 0)
        refresh()
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, willShow navigationAlert: CPNavigationAlert) {
        mapVC?.alertUp = true
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didDismiss navigationAlert: CPNavigationAlert, dismissalContext: CPNavigationAlert.DismissalContext) {
        mapVC?.alertUp = false
    }

    // Waarschuwing (flitser, politie, werkzaamheden) als melding van CarPlay
    func showAlert(_ title: String, _ sub: String, _ kind: String) {
        guard let mapTemplate = mapTemplate, mapTemplate.currentNavigationAlert == nil else { return }
        let symbol = kind == "cam" ? "camera.fill" : kind == "pol" ? "shield.fill" : kind == "werk" ? "wrench.and.screwdriver.fill" : "exclamationmark.triangle.fill"
        let ok = CPAlertAction(title: "OK", style: .default) { _ in }
        // CarPlay tekent de ondertitel grijs (overdag slecht leesbaar) en laat geen eigen kleuren toe: de afstand staat daarom in de titel.
        // Die toont hoogstens twee regels van ongeveer 14 tekens: korte namen voor de auto, en bij een te lange naam de afstand eerst
        var name = title
        for (long, short) in [("Wegwerkzaamheden", "Wegwerkers"), ("Mobiele flitser", "Flitsauto"), ("Flexflitser", "Flexflits"), ("Trajectcontrole", "Traject"),
                              ("Gevaar op de weg", "Gevaar"), ("Weg afgesloten", "Weg dicht"), ("Rijstrook dicht", "Strook dicht"),
                              ("Hier stond eerder politie", "Eerder politie"), ("Hier flitsten ze eerder", "Eerder flits")] { name = name.replacingOccurrences(of: long, with: short) }
        let text = name.count > 14 ? sub + "\n" + name : name + "\n" + sub
        let alert = CPNavigationAlert(titleVariants: [text], subtitleVariants: nil, image: UIImage(systemName: symbol), primaryAction: ok, secondaryAction: nil, duration: 6)
        mapTemplate.present(navigationAlert: alert, animated: true)
    }

    // Melden vanaf het autoscherm: soort kiezen, daarna de kant van de weg
    func showReport() {
        let kinds: [(String, String, String)] = [("flex", "Flexflitser", "camera.fill"), ("mob", "Mobiele flitser", "camera.fill"), ("pol", "Politie", "shield.fill"),
                                                   ("1", "Ongeluk", "exclamationmark.triangle.fill"), ("3", "Gevaar", "exclamationmark.triangle.fill"), ("9", "Werkzaamheden", "wrench.and.screwdriver.fill")]
        let buttons = kinds.map { k in
            CPGridButton(titleVariants: [k.1], image: UIImage(systemName: k.2) ?? UIImage()) { [weak self] _ in
                let side = CPActionSheetTemplate(title: k.1, message: "Waar staat het?", actions: [
                    CPAlertAction(title: "Op mijn weg", style: .default) { _ in CarState.shared.js("report", k.0 + "|0") },
                    CPAlertAction(title: "Aan de overkant", style: .default) { _ in CarState.shared.js("report", k.0 + "|1") },
                    CPAlertAction(title: "Annuleer", style: .cancel) { _ in }
                ])
                self?.popRoot {
                    self?.interfaceController?.presentTemplate(side, animated: true) { _, _ in }
                }
            }
        }
        interfaceController?.pushTemplate(CPGridTemplate(title: "Melden", gridButtons: buttons), animated: true) { _, _ in }
    }

    @available(iOS 18.0, *)
    func laneGuidance(_ code: String) -> CPLaneGuidance? {
        var lanes: [CPLane] = []
        for part in code.split(separator: ";") {
            let halves = part.split(separator: ">", omittingEmptySubsequences: false)
            let angles = (halves.first ?? "").split(separator: "/").compactMap { Double($0) }.map { Measurement(value: $0, unit: UnitAngle.degrees) }
            if halves.count > 1, let f = Double(halves[1]) {
                let others = angles.filter { $0.value != f }
                lanes.append(CPLane(angles: others, highlightedAngle: Measurement(value: f, unit: UnitAngle.degrees), isPreferred: true))
            } else if !angles.isEmpty {
                lanes.append(CPLane(angles: angles))
            }
        }
        guard lanes.count > 1 else { return nil }
        let g = CPLaneGuidance()
        g.lanes = lanes
        g.instructionVariants = ["Volg de aangegeven rijstrook"]
        return g
    }

    // Bestemming kiezen op het autoscherm: favorieten en recent, met zoeken
    func showPlaces(stop: Bool = false) {
        let s = CarState.shared
        s.js("places")
        var items: [CPListItem] = []
        for (i, p) in s.places.enumerated() {
            let item = CPListItem(text: p.0, detailText: p.1)
            item.handler = { [weak self] _, done in
                CarState.shared.js(stop ? "stop2" : "go", i)
                self?.popRoot()
                done()
            }
            items.append(item)
        }
        if items.isEmpty {
            items.append(CPListItem(text: s.webReady ? "Nog geen bestemmingen" : "Sluip laadt nog",
                                    detailText: s.webReady ? "Gebruik Zoeken, of sla Thuis en Werk op in de app" : "Open Sluip één keer op je iPhone als dit blijft staan"))
        }
        let list = CPListTemplate(title: stop ? "Tussenstop" : "Bestemming", sections: [CPListSection(items: items)])
        list.trailingNavigationBarButtons = [CPBarButton(title: "Zoeken") { [weak self] _ in
            self?.searchMode = stop ? "stop" : "zoek"
            let search = CPSearchTemplate()
            search.delegate = self
            self?.interfaceController?.pushTemplate(search, animated: true) { _, _ in }
        }]
        interfaceController?.pushTemplate(list, animated: true) { _, _ in }
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, updatedSearchText searchText: String, completionHandler: @escaping ([CPListItem]) -> Void) {
        searchDone?([])
        searchDone = nil
        searchWork?.cancel()
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if searchMode == "ai" {
            // Vertel je route: de hele zin gaat naar de app zodra je hem kiest of op Zoek drukt
            aiText = q
            if q.isEmpty { completionHandler([]); return }
            let item = CPListItem(text: "Toon routes", detailText: q)
            item.userInfo = -1
            completionHandler([item])
            return
        }
        guard q.count >= 3 else { completionHandler([]); return }
        searchDone = completionHandler
        searchQuery = q
        // Pas zoeken als je even stopt met typen (±350 ms), niet bij elke letter
        let work = DispatchWorkItem { CarState.shared.js("search", q) }
        searchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func deliverResults(_ q: String) {
        guard q == searchQuery, let done = searchDone else { return }
        searchDone = nil
        var items: [CPListItem] = []
        for (i, p) in CarState.shared.results.enumerated() {
            let item = CPListItem(text: p.0, detailText: p.1)
            item.userInfo = i
            items.append(item)
        }
        done(items)
    }

    func searchTemplate(_ searchTemplate: CPSearchTemplate, selectedResult item: CPListItem, completionHandler: @escaping () -> Void) {
        if searchMode == "ai" {
            if !aiText.isEmpty { CarState.shared.js("ai", aiText) }
        } else if let i = item.userInfo as? Int {
            CarState.shared.js(searchMode == "stop" ? "stopResult" : "goResult", i)
        }
        popRoot()
        completionHandler()
    }

    // Afstand zoals in de app: vanaf 1 km in kilometers met één decimaal (boven 10 km hele kilometers), daaronder in meters
    func distance(_ meters: Double) -> Measurement<UnitLength> {
        if meters >= 10000 { return Measurement(value: (meters / 1000).rounded(), unit: UnitLength.kilometers) }
        if meters >= 1000 { return Measurement(value: (meters / 100).rounded() / 10, unit: UnitLength.kilometers) }
        let step: Double = meters >= 300 ? 50 : 10
        return Measurement(value: max(0, (meters / step).rounded() * step), unit: UnitLength.meters)
    }

    func refresh() {
        let s = CarState.shared
        mapVC?.update(state: s)
        guard let mapTemplate = mapTemplate else { return }
        // Ook na `end` (route leeg): routekeuze weghalen, terug naar de vrije kaart
        if previewTrip != nil, s.navigating || s.route.isEmpty {
            mapTemplate.hideTripPreviews()
            previewTrip = nil
            mapVC?.follow = true
        }
        let state = panning ? "pan" : (s.navigating ? "nav" : (previewTrip != nil ? "kies" : "vrij"))
        if barState != state {
            barState = state
            mapTemplate.mapButtons = s.navigating ? navButtons : freeButtons
            if panning {
                mapTemplate.leadingNavigationBarButtons = []
                mapTemplate.trailingNavigationBarButtons = [CPBarButton(title: "Klaar") { [weak self] _ in
                    self?.mapTemplate?.dismissPanningInterface(animated: true)
                }]
            } else if s.navigating {
                mapTemplate.leadingNavigationBarButtons = [CPBarButton(title: "Melden") { [weak self] _ in self?.showReport() },
                                                           CPBarButton(title: "Meer") { [weak self] _ in self?.showMenu() }]
                mapTemplate.trailingNavigationBarButtons = [CPBarButton(title: "Stop") { _ in CarState.shared.js("stop") }]
            } else if previewTrip != nil {
                mapTemplate.leadingNavigationBarButtons = [CPBarButton(title: "Opties") { [weak self] _ in self?.showMenu() }]
                mapTemplate.trailingNavigationBarButtons = [CPBarButton(title: "Annuleer") { [weak self] _ in
                    self?.mapTemplate?.hideTripPreviews()
                    self?.previewTrip = nil
                    self?.mapVC?.follow = true
                    CarState.shared.js("cancel")
                    self?.refresh()
                }]
            } else {
                mapTemplate.leadingNavigationBarButtons = [CPBarButton(title: "Bestemming") { [weak self] _ in self?.showPlaces() }]
                mapTemplate.trailingNavigationBarButtons = [CPBarButton(title: "Meer") { [weak self] _ in self?.showMenu() }]
            }
        }
        if s.navigating {
            // Alleen een nieuwe sessie bij een andere rit; een bijgewerkte lijn naar dezelfde bestemming laat de sessie doorlopen
            if session == nil || lastTrip != s.tripVersion {
                session?.cancelTrip()
                let zero = CLLocationCoordinate2D(latitude: 0, longitude: 0)
                let origin = MKMapItem(placemark: MKPlacemark(coordinate: s.position ?? s.route.first ?? zero))
                let destination = MKMapItem(placemark: MKPlacemark(coordinate: s.route.last ?? s.position ?? zero))
                destination.name = s.dest
                let choice = CPRouteChoice(summaryVariants: [s.dest], additionalInformationVariants: [], selectionSummaryVariants: [])
                let t = CPTrip(origin: origin, destination: destination, routeChoices: [choice])
                trip = t
                session = mapTemplate.startNavigationSession(for: t)
                NSLog("SLUIPTEST sessie gestart trip=%d", s.tripVersion)
                lastTrip = s.tripVersion
                lastKey = ""
            }
            guard let session = session, let trip = trip else { return }
            let toTurn = CPTravelEstimates(distanceRemaining: distance(s.distM), timeRemaining: 0)
            let key = s.maneuverKey + "|" + s.lanes
            if key != lastKey {
                let m = CPManeuver()
                m.instructionVariants = [s.text]
                m.symbolImage = UIImage(systemName: s.symbol)?.withTintColor(sluipAccent, renderingMode: .alwaysOriginal)
                m.initialTravelEstimates = toTurn
                if #available(iOS 18.0, *) {
                    if let g = laneGuidance(s.lanes) {
                        m.linkedLaneGuidance = g
                        session.add([g])
                        session.currentLaneGuidance = g
                    } else {
                        session.currentLaneGuidance = nil
                    }
                }
                session.upcomingManeuvers = [m]
                maneuver = m
                lastKey = key
            }
            if let m = maneuver {
                session.updateEstimates(toTurn, for: m)
            }
            let total = CPTravelEstimates(distanceRemaining: distance(s.leftM), timeRemaining: s.remS)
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
