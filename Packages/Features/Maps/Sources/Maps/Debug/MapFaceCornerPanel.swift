// ⚠️ THE WHOLE FILE: DEBUG only — the owner's slider for #2949's k, removed
// once a value is picked.
#if DEBUG
import DebugDashboard
import DesignSystem
import Foundation
import UIKit

/// The debug dashboard's "Map: face corner" (#2949): k, how fast a media
/// face's corner grows with its side past the classic face's
/// (`MapFaceCornerRule`), from 0.5 to 1 (1: the same shape at every size, as
/// before). Live: the faces read it at their next frame, the placement at its
/// next pass. Remembered across launches; Reset goes back to the shipped k.
@MainActor
public enum MapFaceCornerPanel {
    static let key = "debug.map.faceCornerGrowth"

    /// The k set on the slider, nil: the shipped one.
    static func growth(in defaults: UserDefaults = .standard) -> Double? {
        guard defaults.object(forKey: key) != nil else { return nil }
        let value = defaults.double(forKey: key)
        let range = MapFaceCornerRule.growthRange
        return min(max(value, range.lowerBound), range.upperBound)
    }

    public static var entry: DebugDashboard.Entry {
        DebugDashboard.Entry(title: "Map: face corner", symbol: "square.on.circle") {
            MapFaceCornerSliderViewController(defaults: .standard)
        }
    }
}

/// The slider itself: k and its effect on the heard preview's corner.
@MainActor
final class MapFaceCornerSliderViewController: UIViewController {
    private let defaults: UserDefaults
    private let slider = UISlider()
    private let value = UILabel()

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init(nibName: nil, bundle: nil)
        title = "Map: face corner"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        let range = MapFaceCornerRule.growthRange
        slider.minimumValue = Float(range.lowerBound)
        slider.maximumValue = Float(range.upperBound)
        slider.value = Float(MapFaceCornerPanel.growth(in: defaults) ?? MapFaceCornerRule.shipped.growth)
        slider.addAction(UIAction { [weak self] _ in self?.changed() }, for: .valueChanged)
        value.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        value.numberOfLines = 0
        let note = UILabel()
        note.text = "How fast a media face's corner grows past the classic 48 pt face: corner ∝ side^k. "
            + "1 keeps today's proportional shape. The faces follow at their next frame."
        note.font = .appFont(forTextStyle: .footnote)
        note.textColor = .secondaryLabel
        note.numberOfLines = 0
        let reset = UIButton(configuration: .gray())
        reset.configuration?.title = "Reset to the shipped k"
        reset.addAction(UIAction { [weak self] _ in self?.reset() }, for: .primaryActionTriggered)
        let stack = UIStackView(arrangedSubviews: [value, slider, note, reset])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 24),
        ])
        show()
    }

    private func changed() {
        let k = (Double(slider.value) * 100).rounded() / 100
        defaults.set(k, forKey: MapFaceCornerPanel.key)
        show()
    }

    private func reset() {
        defaults.removeObject(forKey: MapFaceCornerPanel.key)
        slider.value = Float(MapFaceCornerRule.shipped.growth)
        show()
    }

    private func show() {
        let k = MapFaceCornerPanel.growth(in: defaults) ?? MapFaceCornerRule.shipped.growth
        let rule = MapFaceCornerRule(growth: k)
        let preview = rule.cornerPoints(MapFaceShape.squareCorner, shortHalf: 67)
        value.text = String(
            format: "k = %.2f\nheard preview (134 pt): corner %.1f pt, n = %.2f\nclassic face (48 pt): 19.2 pt, n = 2.60",
            k, preview, MapFaceShape.exponent(corner: rule.corner(MapFaceShape.squareCorner, side: 134))
        )
    }
}

// The dashboard pushes it on its stack: the plain content ground, left by
// the stack's back (`ScreenGroundGuardTests`, `StackScreenGuardTests`).
extension MapFaceCornerSliderViewController: GroundedScreen {
    var ground: ScreenGround { .content }
}

extension MapFaceCornerSliderViewController: StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
}
#endif
