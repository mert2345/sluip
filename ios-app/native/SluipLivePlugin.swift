import Foundation
import Capacitor
import ActivityKit
import CoreLocation

// Brug tussen de webapp en de Live Activity (vergrendelscherm, Dynamic Island en CarPlay-dashboard).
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
        CAPPluginMethod(name: "end", returnType: CAPPluginReturnPromise)
    ]

    override public func load() {
        CarState.shared.runJS = { [weak self] code in
            DispatchQueue.main.async { self?.bridge?.webView?.evaluateJavaScript(code, completionHandler: nil) }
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
        let car = CarState.shared
        car.places = pairs(call)
        car.webReady = call.getBool("ready") ?? true
        car.flowKey = call.getString("flow") ?? ""
        car.changed()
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
        let car = CarState.shared
        car.marks = Array(zip(kinds, pts))
        car.marksVersion += 1
        car.changed()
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
        let car = CarState.shared
        car.listItems = pairs(call)
        car.listTitle = call.getString("title") ?? ""
        car.listCmd = call.getString("cmd") ?? ""
        DispatchQueue.main.async { car.onList?() }
        call.resolve()
    }

    // Kort bericht op het autoscherm (bijvoorbeeld "Tussenstop toegevoegd")
    @objc func note(_ call: CAPPluginCall) {
        let t = call.getString("text") ?? ""
        DispatchQueue.main.async { CarState.shared.onNote?(t) }
        call.resolve()
    }

    // Routekeuze op het autoscherm
    @objc func options(_ call: CAPPluginCall) {
        let car = CarState.shared
        car.options = pairs(call)
        car.optionsDest = call.getString("dest") ?? "Bestemming"
        if let la = call.getDouble("lat"), let lo = call.getDouble("lon") { car.optionsCoord = CLLocationCoordinate2D(latitude: la, longitude: lo) }
        car.route = coords(call.getArray("pts") ?? [])
        car.routeVersion += 1
        car.preview = true
        car.dest = car.optionsDest
        DispatchQueue.main.async { car.onOptions?(); car.onChange?() }
        call.resolve()
    }

    // Zoekresultaten voor het zoekscherm op het autoscherm
    @objc func results(_ call: CAPPluginCall) {
        let car = CarState.shared
        car.results = pairs(call)
        let q = call.getString("q") ?? ""
        DispatchQueue.main.async { car.onResults?(q) }
        call.resolve()
    }

    @objc func update(_ call: CAPPluginCall) {
        // CarPlay-scherm bijwerken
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
        Task {
            let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(180))
            if let current = Activity<SluipAttributes>.activities.first {
                await current.update(content)
                call.resolve(["ok": true])
            } else {
                do {
                    _ = try Activity<SluipAttributes>.request(attributes: SluipAttributes(dest: dest), content: content, pushType: nil)
                    call.resolve(["ok": true, "started": true])
                } catch {
                    call.resolve(["ok": false, "reason": error.localizedDescription])
                }
            }
        }
    }

    // Route voor de CarPlay-kaart: platte lijst [lat, lon, lat, lon, ...]
    @objc func route(_ call: CAPPluginCall) {
        let raw = call.getArray("pts") ?? []
        var pts: [CLLocationCoordinate2D] = []
        var i = 0
        while i + 1 < raw.count {
            if let la = (raw[i] as? Double) ?? (raw[i] as? NSNumber)?.doubleValue,
               let lo = (raw[i + 1] as? Double) ?? (raw[i + 1] as? NSNumber)?.doubleValue {
                pts.append(CLLocationCoordinate2D(latitude: la, longitude: lo))
            }
            i += 2
        }
        let car = CarState.shared
        car.route = pts
        car.routeVersion += 1
        car.preview = call.getBool("preview") ?? false
        car.dest = call.getString("dest") ?? car.dest
        car.changed()
        call.resolve()
    }

    // Positie en resterende afstanden, elke gps-meting
    @objc func pos(_ call: CAPPluginCall) {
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
        call.resolve()
    }

    @objc func end(_ call: CAPPluginCall) {
        let car = CarState.shared
        car.navigating = false
        car.lanes = ""
        car.preview = false
        car.route = []
        car.routeVersion += 1
        car.changed()
        guard #available(iOS 16.2, *) else { call.resolve(); return }
        Task {
            for activity in Activity<SluipAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            call.resolve()
        }
    }
}
