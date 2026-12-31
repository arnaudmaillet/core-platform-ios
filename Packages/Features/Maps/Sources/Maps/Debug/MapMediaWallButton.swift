#if DEBUG
import CoreModels
import DesignSystem
import LaunchArguments
import UIKit

/// The way to the wall of media (#3244) until the globe leads to it: a small
/// button on the map, while the dashboard's `-media-wall` is on.
@MainActor
final class MapMediaWallButton {
    private let makeWall: () -> UIViewController?
    private let button = UIButton(configuration: .glass())
    private var tokens = NotificationTokens()

    init(makeWall: @escaping () -> UIViewController?) {
        self.makeWall = makeWall
    }

    func attach(to map: UIViewController) {
        button.configuration?.cornerStyle = .capsule
        button.configuration?.image = AppSymbol.gallery.image(role: .control)
        button.accessibilityLabel = "Wall of media"
        button.addAction(UIAction { [weak self, weak map] _ in
            guard let wall = self?.makeWall() else { return }
            map?.navigationController?.pushViewController(wall, animated: true)
        }, for: .primaryActionTriggered)
        map.view.addSubview(button)
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: map.view.leadingAnchor, constant: Spacing.lg),
            button.topAnchor.constraint(equalTo: map.view.safeAreaLayoutGuide.topAnchor, constant: Spacing.lg)
        ])
        // Heard on the writer's thread, never queued on the main one
        // (`MapStylePicker.observeSwitch`).
        tokens.add(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: nil
        ) { [weak self] _ in Task { @MainActor in self?.followSwitch() } })
        followSwitch()
    }

    private func followSwitch() { button.isHidden = !DebugFlags.isOn("-media-wall") }
}
#endif
