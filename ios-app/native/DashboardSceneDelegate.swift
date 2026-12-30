import CarPlay
import UIKit

// Het CarPlay-dashboard (het kleine vak naast de muziek): de volgende afslag met afstand, en Thuis en Werk als snelknoppen.
class DashboardSceneDelegate: UIResponder, CPTemplateApplicationDashboardSceneDelegate {
    var window: UIWindow?
    let icon = UIImageView()
    let distLabel = UILabel()
    let textLabel = UILabel()
    // Snelknop ingedrukt voordat de webapp de bestemmingen had gestuurd: die vragen we op en dan starten we alsnog
    var pending: String?
    var tries = 0

    func templateApplicationDashboardScene(_ templateApplicationDashboardScene: CPTemplateApplicationDashboardScene,
                                           didConnect dashboardController: CPDashboardController,
                                           to window: UIWindow) {
        self.window = window
        let vc = UIViewController()
        vc.view.backgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.09, alpha: 1)
        icon.tintColor = UIColor(red: 0.176, green: 0.831, blue: 0.749, alpha: 1)
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 30, weight: .bold)
        distLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 22, weight: .bold)
        distLabel.textColor = .white
        textLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        textLabel.textColor = UIColor(white: 1, alpha: 0.75)
        textLabel.numberOfLines = 2
        textLabel.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [icon, distLabel, textLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        vc.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: vc.view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: vc.view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: vc.view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: vc.view.safeAreaLayoutGuide.trailingAnchor, constant: -8)
        ])
        window.rootViewController = vc
        // CarPlay toont de snelknoppen alleen als er niet genavigeerd wordt; een tik opent daarna het volledige Sluip-scherm
        dashboardController.shortcutButtons = [shortcut("Thuis", "house.fill"), shortcut("Werk", "briefcase.fill")]
        CarState.shared.onDash = { [weak self] in self?.refresh() }
        refresh()
    }

    func templateApplicationDashboardScene(_ templateApplicationDashboardScene: CPTemplateApplicationDashboardScene,
                                           didDisconnect dashboardController: CPDashboardController,
                                           from window: UIWindow) {
        CarState.shared.onDash = nil
        pending = nil
        self.window = nil
    }

    func shortcut(_ title: String, _ symbol: String) -> CPDashboardButton {
        CPDashboardButton(titleVariants: [title], subtitleVariants: ["Route kiezen"], image: UIImage(systemName: symbol) ?? UIImage()) { [weak self] _ in
            self?.go(title)
        }
    }

    // Zelfde opdracht als de lijst "Bestemming" in CarPlay: `go` met het volgnummer in de bestemmingenlijst van de webapp
    func go(_ title: String) {
        let s = CarState.shared
        if let i = s.places.firstIndex(where: { $0.0 == title }) { s.js("go", i); return }
        pending = title
        tries = 0
        askPlaces()
    }

    func askPlaces() {
        guard pending != nil else { return }
        guard tries < 15 else { pending = nil; return }
        tries += 1
        CarState.shared.js("places")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.askPlaces() }
    }

    func refresh() {
        let s = CarState.shared
        if let p = pending, let i = s.places.firstIndex(where: { $0.0 == p }) {
            pending = nil
            s.js("go", i)
        }
        if s.navigating {
            icon.image = UIImage(systemName: s.symbol) ?? UIImage(systemName: "arrow.up")
            let m = max(0, s.distM)
            distLabel.text = m >= 1000 ? String(format: "%.1f km", m / 1000).replacingOccurrences(of: ".", with: ",") : "\(Int((m / 10).rounded() * 10)) m"
            textLabel.text = s.text
        } else {
            icon.image = UIImage(systemName: "location.north.fill")
            distLabel.text = "Sluip"
            textLabel.text = "Kies Thuis of Werk"
        }
    }
}
