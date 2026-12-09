import Foundation
import ActivityKit

// Gedeeld door de app en de widget-uitbreiding: wat de Live Activity laat zien.
@available(iOS 16.2, *)
struct SluipAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var symbol: String   // SF Symbol voor de afslag
        var dist: String     // "350 m"
        var road: String     // "Rijswijkseweg"
        var eta: String      // "17:42"
        var left: String     // "24 min · 18 km"
    }
    var dest: String
}
