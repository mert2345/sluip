import Foundation
import UIKit
import Capacitor
import ActivityKit
import CoreLocation
import MapLibre
import UserNotifications

// Brug tussen de webapp en de Live Activity (vergrendelscherm, Dynamic Island en CarPlay-dashboard).
// Capacitor roept de methoden aan op een achtergrondwachtrij; CarState wordt alleen op de main-thread veranderd,
// want CarPlay leest hem daar (tot 30 keer per seconde).
@objc(SluipLivePlugin)
public class SluipLivePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "SluipLivePlugin"
    public let jsName = "SluipLive"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "update", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "route", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pos", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "places", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "marks", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "alert", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "options", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "list", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "note", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "results", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "remind", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "weg", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "end", returnType: CAPPluginReturnPromise)
    ]

    // Live Activity die niet kon starten (bijvoorbeeld rit vanuit CarPlay met de telefoon op slot); opnieuw zodra de app voorgrond krijgt.
    // Alleen op de main-thread gebruiken.
    private var pendingLive: Any?

    override public func load() {
        CarState.shared.runJS = { [weak self] code in
            DispatchQueue.main.async { self?.bridge?.webView?.evaluateJavaScript(code, completionHandler: nil) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(retryLive), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(retryLive), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func retryLive() {
        guard #available(iOS 16.2, *) else { return }
        Task { @MainActor in
            guard let p = self.pendingLive as? (SluipAttributes.ContentState, String) else { return }
            _ = await self.live(p.0, dest: p.1)
        }
    }

    @available(iOS 16.2, *)
    @MainActor private func live(_ state: SluipAttributes.ContentState, dest: String) async -> [String: Any] {
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(180))
        if let current = Activity<SluipAttributes>.activities.first {
            pendingLive = nil
            await current.update(content)
            return ["ok": true]
        }
        do {
            _ = try Activity<SluipAttributes>.request(attributes: SluipAttributes(dest: dest), content: content, pushType: nil)
            pendingLive = nil
            return ["ok": true, "started": true]
        } catch {
            pendingLive = (state, dest)
            return ["ok": false, "reason": error.localizedDescription]
        }
    }

    private func pairs(_ call: CAPPluginCall) -> [(String, String)] {
        var out: [(String, String)] = []
        for item in call.getArray("items") ?? [] {
            if let d = item as? [String: Any] {
                out.append(((d["t"] as? String) ?? "", (d["s"] as? String) ?? ""))
            }
        }
        return out
    }

    // Favorieten en recente bestemmingen voor de lijst op het autoscherm
    @objc func places(_ call: CAPPluginCall) {
        let items = pairs(call)
        DispatchQueue.main.async {
            let car = CarState.shared
            car.places = items
            car.webReady = call.getBool("ready") ?? true
            car.flowKey = call.getString("flow") ?? ""
            car.changed()
        }
        call.resolve()
    }

    private func coords(_ raw: [Any]) -> [CLLocationCoordinate2D] {
        var pts: [CLLocationCoordinate2D] = []
        var i = 0
        while i + 1 < raw.count {
            if let la = (raw[i] as? Double) ?? (raw[i] as? NSNumber)?.doubleValue,
               let lo = (raw[i + 1] as? Double) ?? (raw[i + 1] as? NSNumber)?.doubleValue {
                pts.append(CLLocationCoordinate2D(latitude: la, longitude: lo))
            }
            i += 2
        }
        return pts
    }

    // Flitsers, werkzaamheden en eigen meldingen als punten op de autokaart
    @objc func marks(_ call: CAPPluginCall) {
        let kinds = (call.getArray("k") ?? []).map { ($0 as? String) ?? "let" }
        let pts = coords(call.getArray("p") ?? [])
        DispatchQueue.main.async {
            let car = CarState.shared
            car.marks = Array(zip(kinds, pts))
            car.marksVersion += 1
            car.changed()
        }
        call.resolve()
    }

    // Waarschuwing op het autoscherm (tegelijk met de gesproken melding)
    @objc func alert(_ call: CAPPluginCall) {
        let t = call.getString("title") ?? "", s = call.getString("sub") ?? "", k = call.getString("kind") ?? "let"
        DispatchQueue.main.async { CarState.shared.onAlert?(t, s, k) }
        call.resolve()
    }

    // Keuzelijst op het autoscherm; een keuze gaat terug naar de webapp als opdracht `cmd` met het volgnummer
    @objc func list(_ call: CAPPluginCall) {
        let items = pairs(call)
        DispatchQueue.main.async {
            let car = CarState.shared
            car.listItems = items
            car.listTitle = call.getString("title") ?? ""
            car.listCmd = call.getString("cmd") ?? ""
            car.onList?()
        }
        call.resolve()
    }

    // Vertrekmeldingen voor vaste ritten: elke week op de dagen en het tijdstip die de webapp doorgeeft.
    // De oude meldingen worden altijd eerst gewist (alleen die van Sluip zelf, herkenbaar aan 'sluip.vertrek.'); een lege lijst zet ze dus uit. Toestemming wordt pas gevraagd als er iets te melden is.
    @objc func remind(_ call: CAPPluginCall) {
        let items = call.getArray("items") ?? []
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { old in
            center.removePendingNotificationRequests(withIdentifiers: old.map { $0.identifier }.filter { $0.hasPrefix("sluip.vertrek.") })
            if items.isEmpty { call.resolve(["n": 0]); return }
            center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
                guard ok else { call.resolve(["n": 0, "reason": "geen toestemming"]); return }
                var n = 0
                for (i, item) in items.enumerated() {
                    guard let d = item as? [String: Any], let h = d["h"] as? Int, let m = d["m"] as? Int else { continue }
                    let content = UNMutableNotificationContent()
                    content.title = (d["title"] as? String) ?? "Sluip"
                    content.body = (d["body"] as? String) ?? ""
                    content.sound = .default
                    for wd in (d["wd"] as? [Int]) ?? [] where (1...7).contains(wd) {
                        var when = DateComponents()
                        when.weekday = wd; when.hour = h; when.minute = m
                        center.add(UNNotificationRequest(identifier: "sluip.vertrek.\(i).\(wd)", content: content,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)))
                        n += 1
                    }
                }
                NSLog("SLUIPTEST vertrekmeldingen %d", n)
                call.resolve(["n": n])
            }
        }
    }

    // Kort bericht op het autoscherm (bijvoorbeeld "Tussenstop toegevoegd")
    @objc func note(_ call: CAPPluginCall) {
        let t = call.getString("text") ?? ""
        DispatchQueue.main.async { CarState.shared.onNote?(t) }
        call.resolve()
    }

    // Routekeuze op het autoscherm
    @objc func options(_ call: CAPPluginCall) {
        let items = pairs(call)
        let pts = coords(call.getArray("pts") ?? [])
        DispatchQueue.main.async {
            let car = CarState.shared
            car.options = items
            car.optionsDest = call.getString("dest") ?? "Bestemming"
            if let la = call.getDouble("lat"), let lo = call.getDouble("lon") { car.optionsCoord = CLLocationCoordinate2D(latitude: la, longitude: lo) }
            car.preview = true
            car.setRoute(pts, dest: car.optionsDest)
            car.onOptions?()
            car.changed()
        }
        call.resolve()
    }

    // Zoekresultaten voor het zoekscherm op het autoscherm
    @objc func results(_ call: CAPPluginCall) {
        let items = pairs(call)
        let q = call.getString("q") ?? ""
        DispatchQueue.main.async {
            CarState.shared.results = items
            CarState.shared.onResults?(q)
        }
        call.resolve()
    }

    @objc func update(_ call: CAPPluginCall) {
        // CarPlay-scherm bijwerken
        DispatchQueue.main.async {
            let car = CarState.shared
            car.navigating = true
            car.symbol = call.getString("symbol") ?? "arrow.up"
            car.text = call.getString("text") ?? call.getString("road") ?? ""
            car.maneuverKey = car.symbol + "|" + car.text
            car.dest = call.getString("dest") ?? car.dest
            if let v = call.getDouble("distM") { car.distM = v }
            if let v = call.getDouble("remS") { car.remS = v }
            if let v = call.getDouble("leftM") { car.leftM = v }
            car.changed()
        }
        // Live Activity bijwerken
        guard #available(iOS 16.2, *) else { call.resolve(["ok": false]); return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { call.resolve(["ok": false, "reason": "uit"]); return }
        let state = SluipAttributes.ContentState(
            symbol: call.getString("symbol") ?? "arrow.up",
            dist: call.getString("dist") ?? "",
            road: call.getString("road") ?? "",
            eta: call.getString("eta") ?? "",
            left: call.getString("left") ?? "")
        let dest = call.getString("dest") ?? "Bestemming"
        Task { @MainActor in
            call.resolve(await self.live(state, dest: dest))
        }
    }

    // Route voor de CarPlay-kaart: platte lijst [lat, lon, lat, lon, ...]
    @objc func route(_ call: CAPPluginCall) {
        let pts = coords(call.getArray("pts") ?? [])
        DispatchQueue.main.async {
            let car = CarState.shared
            car.preview = call.getBool("preview") ?? false
            // Zelfde bestemming en eindpunt: alleen de lijn bijwerken, de navigatiesessie in CarPlay loopt door
            car.setRoute(pts, dest: call.getString("dest") ?? car.dest)
            car.changed()
        }
        call.resolve()
    }

    // Positie en resterende afstanden, elke gps-meting
    @objc func pos(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let car = CarState.shared
            // De webweergave krijgt de gps trager (zeker met het scherm op slot); alleen gebruiken als de eigen meting ontbreekt
            let fresh = Date().timeIntervalSince(car.nativeFix) < 3
            if !fresh, let la = call.getDouble("lat"), let lo = call.getDouble("lon") {
                car.position = CLLocationCoordinate2D(latitude: la, longitude: lo)
            }
            if !fresh, let h = call.getDouble("heading") { car.heading = h }
            if let v = call.getDouble("distM") { car.distM = v }
            if let v = call.getDouble("remS") { car.remS = v }
            if let v = call.getDouble("leftM") { car.leftM = v }
            if let l = call.getString("lanes") { car.lanes = l }
            if !fresh, let v = call.getDouble("spd") { car.speedKmh = Int(v) }
            if let v = call.getDouble("lim") { car.limitKmh = Int(v) }
            car.changed()
            // Is het autoscherm aangesloten, en draait de webapp onzichtbaar achter de autokaart? Dan stuurt hij de wegen alleen hierheen.
            call.resolve(["car": car.onChange != nil, "achter": SluipWeb.shared.parent != nil])
        }
    }

    // Wegbeeld met rijstroken aan of uit; `data` (GeoJSON) en `path` komen alleen mee als de weg veranderd is
    @objc func weg(_ call: CAPPluginCall) {
        var on = call.getBool("on") ?? false
        let pts = coords(call.getArray("path") ?? [])
        var shape: MLNShape?
        if let text = call.getString("data") {
            shape = try? MLNShape(data: Data(text.utf8), encoding: String.Encoding.utf8.rawValue)
            if shape == nil { on = false; NSLog("SLUIPTEST weg: gegevens onleesbaar") }
        }
        DispatchQueue.main.async {
            let car = CarState.shared
            if let shape = shape {
                car.wegShape = shape
                car.wegPath = pts
                car.wegVersion += 1
            }
            car.wegOn = on
            car.changed()
            call.resolve()
        }
    }

    // Rit beëindigen; ook bij het opstarten van de webapp als die niet navigeert, zodat CarPlay na herladen terugvalt op de vrije kaart
    @objc func end(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let car = CarState.shared
            car.navigating = false
            car.lanes = ""
            car.wegOn = false
            car.wegShape = nil
            car.wegPath = []
            car.preview = false
            car.setRoute([], dest: car.dest)
            car.changed()
        }
        guard #available(iOS 16.2, *) else { call.resolve(); return }
        Task { @MainActor in
            self.pendingLive = nil
            for activity in Activity<SluipAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            call.resolve()
        }
    }
}
