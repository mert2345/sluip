import Foundation
import CoreLocation

// Gedeelde toestand tussen de webapp (via de plugin) en het CarPlay-scherm.
final class CarState {
    static let shared = CarState()
    var route: [CLLocationCoordinate2D] = []
    var routeVersion = 0
    var dest = ""
    var position: CLLocationCoordinate2D?
    var heading: Double = 0
    // Moment van de laatste meting van de eigen gps van CarPlay; zolang die vers is, wint hij van de (tragere) meting uit de webweergave
    var nativeFix: Date = .distantPast
    var navigating = false
    var symbol = "arrow.up"
    var text = ""
    var maneuverKey = ""
    var distM: Double = 0
    var remS: Double = 0
    var leftM: Double = 0
    var onChange: (() -> Void)?
    // Rijstroken ("0;0/90>90": per strook de richtingen, na > de te volgen richting), meldingen op de kaart, routekeuze en waarschuwingen
    var lanes = ""
    // Snelheid uit de app (terugval als de kaart zelf geen gps-snelheid heeft) en maximumsnelheid op dit stuk van de route (0 = onbekend)
    var speedKmh = 0
    var limitKmh = 0
    var flowKey = ""
    var marks: [(String, CLLocationCoordinate2D)] = []
    var marksVersion = 0
    var preview = false
    var options: [(String, String)] = []
    var optionsDest = ""
    var optionsCoord: CLLocationCoordinate2D?
    var onOptions: (() -> Void)?
    var onAlert: ((String, String, String) -> Void)?
    // Algemene keuzelijst uit de webapp (tankstations, vertrektijden, instellingen) en korte berichten
    var listTitle = ""
    var listCmd = ""
    var listItems: [(String, String)] = []
    var onList: (() -> Void)?
    var onNote: ((String) -> Void)?
    // Bestemmingen en zoekresultaten uit de webapp, en opdrachten terug naar de webapp
    var places: [(String, String)] = []
    var webReady = false
    var results: [(String, String)] = []
    var onResults: ((String) -> Void)?
    var runJS: ((String) -> Void)?

    func js(_ command: String, _ arg: Any? = nil) {
        // Alleen een vaste opdrachtnaam: die komt in een JavaScript-string terecht.
        guard command.range(of: #"^[A-Za-z][A-Za-z0-9]{0,31}$"#, options: .regularExpression) != nil else { return }
        var a = "undefined"
        if let n = arg as? Int { a = String(n) }
        else if let t = arg as? String, let d = try? JSONSerialization.data(withJSONObject: [t]), let j = String(data: d, encoding: .utf8) { a = String(j.dropFirst().dropLast()) }
        runJS?("window.sluipCar && window.sluipCar('\(command)', \(a))")
    }

    func changed() {
        DispatchQueue.main.async { self.onChange?() }
    }
}
