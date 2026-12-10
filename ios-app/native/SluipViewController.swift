import UIKit
import Capacitor

// Eén gedeelde webweergave voor de hele app: het iPhone-scherm toont hem, en als alleen CarPlay actief is draait hij onzichtbaar achter de kaart.
enum SluipWeb {
    static let shared = SluipViewController()

    static func detach() {
        let web = shared
        guard web.parent != nil else { return }
        web.willMove(toParent: nil)
        web.viewIfLoaded?.removeFromSuperview()
        web.removeFromParent()
    }
}

// Registreert de eigen plugin bij het laden van de webweergave.
class SluipViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        NSLog("SLUIPTEST capacitorDidLoad bridge=%@ webView=%@", String(describing: bridge != nil), String(describing: webView != nil))
        bridge?.registerPluginInstance(SluipLivePlugin())
        #if targetEnvironment(simulator)
        // Alleen in de simulator: de koppeling webapp -> CarPlay proefdraaien met een vaste testroute.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            let js = """
            try {
              const info = 'Capacitor=' + (typeof window.Capacitor) + ' native=' + (window.Capacitor && window.Capacitor.isNativePlatform && window.Capacitor.isNativePlatform()) + ' CAP=' + (typeof CAP !== 'undefined' && !!CAP) + ' nat=' + (typeof nat) + ' VER=' + (typeof VER !== 'undefined' ? VER : '?');
              const r = await window.Capacitor.nativePromise('SluipLive', 'route', {pts: [37.7858,-122.4064,37.7873,-122.4083,37.7890,-122.4010,37.7930,-122.4010], dest: 'Testbestemming'});
              const u = await window.Capacitor.nativePromise('SluipLive', 'update', {symbol: 'arrow.turn.up.right', dist: '350 m', road: 'Geary Street', eta: '12:00', left: '5 min', dest: 'Testbestemming', text: 'Sla rechtsaf · Geary Street', distM: 350, remS: 300, leftM: 2100});
              return info + ' route=' + JSON.stringify(r) + ' update=' + JSON.stringify(u);
            } catch (e) { return 'fout: ' + e + ' ' + (e && e.message); }
            """
            NSLog("SLUIPTEST proef start self=%@ webView=%@ url=%@", String(describing: self != nil), String(describing: self?.webView != nil), String(describing: self?.webView?.url))
            self?.webView?.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { result in
                NSLog("SLUIPTEST %@", String(describing: result))
            }
        }
        #endif
    }
}
