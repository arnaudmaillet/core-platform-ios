import UIKit

/// The glass the face's menu grows out of (#2928, `-map-mvp`): the system's
/// glass button laid over the pressed face, its picture inside, whose menu
/// morphs out of it — the row's long press (#2757), never a context lift.
///
/// A face is drawn in Metal and has no view of its own: the button stands
/// over it for the menu's life, and leaves when the menu does.
final class MapFaceMenuButton: UIButton {
    /// The menu went: the button leaves.
    var onMenuEnd: (() -> Void)?

    /// A glass button over `frame`, wearing `picture` cut to `corner`, its
    /// menu `menu`.
    static func make(frame: CGRect, corner: CGFloat, picture: UIImage?, menu: UIMenu) -> MapFaceMenuButton {
        let button = MapFaceMenuButton(type: .custom)
        button.frame = frame
        let face = UIImageView(image: picture)
        face.contentMode = .scaleAspectFill
        face.clipsToBounds = true
        face.layer.cornerRadius = corner
        face.layer.cornerCurve = .continuous
        face.isUserInteractionEnabled = false
        var configuration = UIButton.Configuration.glass()
        configuration.background.customView = face
        configuration.background.cornerRadius = corner
        configuration.cornerStyle = .fixed
        button.configuration = configuration
        button.menu = menu
        button.showsMenuAsPrimaryAction = true
        button.isAccessibilityElement = false
        return button
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        guard let animator else { return finish() }
        animator.addCompletion { [weak self] in self?.finish() }
    }

    private func finish() {
        onMenuEnd?()
        onMenuEnd = nil
    }
}
