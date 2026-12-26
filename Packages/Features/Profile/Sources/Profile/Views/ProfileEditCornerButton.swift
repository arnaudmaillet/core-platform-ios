import DesignSystem
import UIKit

/// ✎, Edit profile, in the banner's bottom-right corner on the viewer's own
/// profile (#2914, the owner 2026-12-13): it edits the banner, the avatar
/// and the name, so it stands with them rather than in the bar.
///
/// A SYSTEM GLASS BUTTON, the bar's own glass (`UIButton.Configuration.glass()`,
/// as the map's locate button and the conversation's way back wear it): 44 pt
/// across (`HeroTray.bubbleSize`), the outline `core.edit` (a control at rest,
/// #2777) in the page's ink. Its glass stretches under the finger by itself:
/// no press of the app's own on top (two scales in a row, #2757).
///
/// ⚠️ THE GLASS IS MADE ON WINDOW ATTACH (#46): materialised off a window it
/// contacts the render server, which stalled a headless CI simulator.
final class ProfileEditCornerButton: UIButton {
    /// Its side: the app's 44 pt bubble.
    static let side: CGFloat = HeroTray.bubbleSize
    static let label = "Edit Profile"
    static let identifier = "profile.edit"

    init(action: @escaping @MainActor () -> Void) {
        super.init(frame: .zero)
        accessibilityLabel = Self.label
        accessibilityIdentifier = Self.identifier
        addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, configuration == nil else { return }
        var glass = UIButton.Configuration.glass()
        glass.setGlyphAlone(AppSymbol.edit.image(role: .control), insets: glass.contentInsets)
        glass.baseForegroundColor = .label
        glass.cornerStyle = .capsule
        configuration = glass
    }
}
