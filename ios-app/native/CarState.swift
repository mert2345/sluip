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
    var navigating = false
    var symbol = "arrow.up"
    var text = ""
    var maneuverKey = ""
    var distM: Double = 0
    var remS: Double = 0
    var leftM: Double = 0
    var onChange: (() -> Void)?
    // Bestemmingen en zoekresultaten uit de webapp, en opdrachten terug naar de webapp
    var places: [(String, String)] = []
    var webReady = false
    var results: [(String, String)] = []
    var onResults: ((String) -> Void)?
    var runJS: ((String) -> Void)?

    func js(_ command: String, _ arg: Any? = nil) {
        var a = "undefined"
        if let n = arg as? Int { a = String(n) }
        else if let t = arg as? String, let d = try? JSONSerialization.data(withJSONObject: [t]), let j = String(data: d, encoding: .utf8) { a = String(j.dropFirst().dropLast()) }
        runJS?("window.sluipCar && window.sluipCar('\(command)', \(a))")
    }

    func changed() {
        DispatchQueue.main.async { self.onChange?() }
    }
}
