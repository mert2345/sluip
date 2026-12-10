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

    func changed() {
        DispatchQueue.main.async { self.onChange?() }
    }
}
