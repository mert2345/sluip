import UIKit
import Capacitor
import CarPlay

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
        bridge?.registerPluginInstance(SluipLivePlugin())
        #if targetEnvironment(simulator)
        // Alleen in de simulator: de koppeling webapp -> CarPlay proefdraaien met vaste testgegevens.
        NSLog("SLUIPTEST capacitorDidLoad bridge=%@ webView=%@", String(describing: bridge != nil), String(describing: webView != nil))
        let pts = "[37.7860,-122.4125,37.7866,-122.4078,37.7885,-122.4082,37.7892,-122.4030]"
        func run(_ after: Double, _ name: String, _ js: String) {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                self?.webView?.callAsyncJavaScript("try { const r = await (async () => { " + js + " })(); return JSON.stringify(r); } catch (e) { return 'fout: ' + e + ' ' + (e && e.message); }", arguments: [:], in: nil, in: .page) { result in
                    NSLog("SLUIPTEST %@ %@", name, String(describing: result))
                }
            }
        }
        run(14, "opties", "return await window.Capacitor.nativePromise('SluipLive','options',{dest:'Testbestemming',lat:37.7892,lon:-122.4030,items:[{t:'8 min · 6,2 km',s:'Snelste · geen tol'},{t:'11 min · 6,0 km',s:'Alternatief 1 · +2 min file'}],pts:\(pts)});")
        // Het wegbeeld op echte wegen (A13); de simulator rijdt dezelfde lijn (ios.yml, `simctl location`)
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let weg = (try? String(contentsOf: root.appendingPathComponent("tests/sim/weg-auto.json"), encoding: .utf8)) ?? "null"
        NSLog("SLUIPTEST wegbestand %d tekens", weg.count)
        run(38, "weg", "const o=\(weg); await window.Capacitor.nativePromise('SluipLive','route',{pts:o.path,dest:'Testbestemming'}); await window.Capacitor.nativePromise('SluipLive','marks',{k:['cam'],p:o.path.slice(360,362)}); return await window.Capacitor.nativePromise('SluipLive','weg',o);")
        run(100, "weg uit", "return await window.Capacitor.nativePromise('SluipLive','weg',{on:false});")
        run(112, "weg aan", "return await window.Capacitor.nativePromise('SluipLive','weg',{on:true});")
        run(34, "rit", "await window.Capacitor.nativePromise('SluipLive','route',{pts:\(pts),dest:'Testbestemming'}); await window.Capacitor.nativePromise('SluipLive','marks',{k:['cam','werk','pol'],p:[37.7866,-122.4078,37.7885,-122.4082,37.7863,-122.4100]}); await window.Capacitor.nativePromise('SluipLive','pos',{lat:37.7861,lon:-122.4118,heading:80,distM:350,remS:300,leftM:2100,lanes:'-90>-90;0;0/90>90;90>90'}); return await window.Capacitor.nativePromise('SluipLive','update',{symbol:'arrow.turn.up.right',dist:'350 m',road:'Geary Street',eta:'12:00',left:'5 min',dest:'Testbestemming',text:'Sla rechtsaf · Geary Street',distM:350,remS:300,leftM:2100});")
        // De langste namen overdag, en 's nachts een naam die niet in te korten is; de tijden vallen samen met de foto's in ios.yml
        for (after, name, kind) in [(92.0, "Trajectcontrole 100", "cam"), (100.0, "Flexflitser 100", "cam"), (108.0, "Gevaar op de weg", "let"), (116.0, "Weg afgesloten", "werk"), (124.0, "Rijstrook dicht", "werk"), (132.0, "Hier flitsten ze eerder", "cam"), (140.0, "Wateroverlast", "let"), (148.0, "Onbekende lange melding", "let")] {
            run(after, "melding " + name, "return await window.Capacitor.nativePromise('SluipLive','alert',{title:'\(name)',sub:'over 1,2 km',kind:'\(kind)'});")
        }
        // Midden in de rit van nacht naar dag (65 s) en weer terug (135 s): zo komen beide kaarten en het omschakelen zelf in beeld
        for (after, style, name) in [(65.0, UIUserInterfaceStyle.light, "dagkaart"), (156.0, .dark, "nachtkaart")] {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) {
                let car = UIApplication.shared.connectedScenes.compactMap({ $0.delegate as? CarPlaySceneDelegate }).first
                car?.mapVC?.overrideUserInterfaceStyle = style
                NSLog("SLUIPTEST %@ gevraagd, CarPlay %@", name, car == nil ? "ontbreekt" : "aanwezig")
            }
        }
        // Slepen rechtstreeks aan de CarPlay-code doorgeven: vijf stapjes naar rechts, vijf naar links, vanuit het wegbeeld tijdens de rit
        DispatchQueue.main.asyncAfter(deadline: .now() + 162) {
            guard let car = UIApplication.shared.connectedScenes.compactMap({ $0.delegate as? CarPlaySceneDelegate }).first, let template = car.mapTemplate else { NSLog("SLUIPTEST sleepproef: geen CarPlay"); return }
            car.mapVC?.follow = true
            car.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                car.mapTemplateDidBeginPanGesture(template)
                for x in [20.0, 20, 20, 20, 20, -20, -20, -20, -20, -20] { car.mapTemplate(template, didUpdatePanGestureWithTranslation: CGPoint(x: x, y: 0), velocity: .zero) }
            }
        }
        run(175, "lijst", "return await window.Capacitor.nativePromise('SluipLive','list',{title:'Instellingen',cmd:'toggle',items:[{t:'Gesproken aanwijzingen',s:'Aan'},{t:'Verkeer op de kaart',s:'Aan'},{t:'Vermijd tolwegen',s:'Uit'}]});")
        run(190, "bericht", "return await window.Capacitor.nativePromise('SluipLive','note',{text:'Tussenstop toegevoegd: Shell Rijswijk'});")
        run(46, "melding", "return await window.Capacitor.nativePromise('SluipLive','alert',{title:'Flitser 50',sub:'over 570 m',kind:'cam'});")
        #endif
    }
}
