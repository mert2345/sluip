import Foundation
import Capacitor
import ActivityKit

// Brug tussen de webapp en de Live Activity (vergrendelscherm, Dynamic Island en CarPlay-dashboard).
@objc(SluipLivePlugin)
public class SluipLivePlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "SluipLivePlugin"
    public let jsName = "SluipLive"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "update", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "end", returnType: CAPPluginReturnPromise)
    ]

    @objc func update(_ call: CAPPluginCall) {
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

    @objc func end(_ call: CAPPluginCall) {
        guard #available(iOS 16.2, *) else { call.resolve(); return }
        Task {
            for activity in Activity<SluipAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            call.resolve()
        }
    }
}
