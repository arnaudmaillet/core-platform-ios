import UIKit

extension PhotoLibrarySaver {
    /// Adding to Photos was refused: why nothing was saved, and the way to turn
    /// it on. iOS asks once; after a refusal only Settings can change it.
    @MainActor
    public static func accessOffAlert(message: String) -> UIAlertController {
        let alert = UIAlertController(title: "Photos access is off", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Not now", style: .cancel))
        alert.addAction(UIAlertAction(title: "Settings", style: .default) { _ in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        })
        return alert
    }
}
