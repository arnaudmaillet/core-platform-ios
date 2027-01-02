import DesignSystem
import MediaCore
import MediaUI
import ThreadKit
import UIKit

/// The author at the top of the writing page: the face and the name. A tap
/// opens the switch between the author's profiles.
final class TextPostAuthorRow: UIControl {
    private let avatar = AvatarView(diameter: 40, size: .avatar)
    private let name = UILabel()
    private let pipeline: ImagePipeline

    init(pipeline: ImagePipeline) {
        self.pipeline = pipeline
        super.init(frame: .zero)
        name.font = .appFont(forTextStyle: .headline)
        name.adjustsFontForContentSizeCategory = true
        name.textColor = .label
        let line = UIStackView(arrangedSubviews: [avatar, name])
        line.alignment = .center
        line.spacing = Spacing.md
        line.isUserInteractionEnabled = false
        line.pin(to: self)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        isAccessibilityElement = true
        accessibilityIdentifier = "textpost.author"
        show(nil, canSwitch: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The face a menu or a popover opens from.
    var face: UIView { avatar }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }

    func show(_ identity: ViewerIdentity?, canSwitch: Bool) {
        avatar.setMonogram(CommentsInputBar.monogram(identity?.name))
        avatar.setPicture(identity?.avatarURL, pipeline: pipeline)
        name.text = identity?.name
        isEnabled = canSwitch
        accessibilityLabel = identity.map { "Posting as \($0.name)" }
        accessibilityHint = canSwitch ? "Switch profile" : nil
        accessibilityTraits = canSwitch ? .button : .staticText
    }
}
