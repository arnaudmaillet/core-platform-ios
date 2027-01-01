import UIKit

/// The bar's second line, under the place's name (#3268): it holds the room of
/// Mapbox's marks, which are the map's own views, seen through the bar.
///
/// ⚠️ IT TAKES THE (i)'S TAP: the navigation bar keeps every touch in its
/// bounds, so the map's own button under it hears none. VoiceOver reads the
/// map's button, and its tap comes here too. The whole line answers, the logo
/// with it: the bar gives it no more height than its own.
final class MapMarksLine: UIControl {
    static let size = CGSize(width: 108, height: 17)

    init(onInfo: @escaping () -> Void) {
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        addAction(UIAction { _ in onInfo() }, for: .touchUpInside)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize { Self.size }
    override func sizeThatFits(_ size: CGSize) -> CGSize { Self.size }
}
