import UIKit
import Capacitor

// Registreert de eigen plugin bij het laden van de webweergave.
class SluipViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(SluipLivePlugin())
    }
}
