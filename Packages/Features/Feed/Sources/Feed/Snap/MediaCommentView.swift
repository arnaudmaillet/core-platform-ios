import DesignSystem
import EmoteKit
import MediaCore
import MediaUI
import ThreadKit
import UIKit

/// What changes between the places a media's comment is drawn (#3151): sizes
/// only. The look is `MediaCommentView`'s, the same for all.
@MainActor
struct MediaCommentRole {
    let faceSide: CGFloat
    /// The face's inset from the view's leading edge.
    let faceInset: CGFloat
    /// Face → text.
    let faceGap: CGFloat
    /// The room after the text.
    let trailingRoom: CGFloat
    let font: UIFont
    let lines: Int

    /// A bubble of the danmaku, in its lane. Its font is read once: the
    /// band's measuring label and every pooled bubble must share it, or a
    /// flight's width would not be its text's.
    static let danmaku = MediaCommentRole(
        faceSide: CommentBandMetrics.bubbleAvatarDiameter, faceInset: 1, faceGap: 6, trailingRoom: Spacing.sm,
        font: UIFont.scaledFont(forTextStyle: .caption1, weight: .semibold), lines: 1
    )

    /// The comments stream's row, over the post's block, and "No comments
    /// yet" in its place. At the text size of the moment: its host sets the
    /// role again when it changes.
    static var stream: MediaCommentRole {
        MediaCommentRole(
            faceSide: 28, faceInset: 0, faceGap: Spacing.sm, trailingRoom: 0,
            font: UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold), lines: 2
        )
    }

    /// Where the text starts.
    var textX: CGFloat { faceInset + faceSide + faceGap }
    /// The view's width for a text `textWidth` wide.
    func width(forText textWidth: CGFloat) -> CGFloat { textX + textWidth + trailingRoom }
}

/// A COMMENT OVER A MEDIA (#3151, the owner 2026-12-24): a small face and
/// white letters, straight over the picture. The danmaku's bubbles, the
/// comments stream and "No comments yet" are this one view; `MediaCommentRole`
/// holds what differs.
///
/// ```
///   stream    (◉)  Love the light in this one,      28 pt face, 13 pt
///                  where was it taken?              semibold, two lines
///   danmaku   (◉) so good 🔥                        20 pt face, 12 pt
///                                                   semibold, one line
/// ```
///
/// - **No ground**: no fill, no blur, no capsule (#2339). The letters wear
///   the app's outline and light shadow (`OutlinedText`).
/// - ⚠️ **THE OUTLINE AND THE SHADOW ARE DRAWN INTO THE TEXT'S PICTURE, ONCE**
///   (`OutlinedCommentLabel`), when the view is configured: a layer that
///   moves or fades carries a finished bitmap. Never a `layer.shadow*` (or a
///   blur, or a mask) on a moving comment: each forces an offscreen render
///   pass per frame over the video.
/// - **It does not move itself**: the danmaku's flights
///   (`SnapCommentTickerView`) and the stream's hard cuts (`SnapSubtitleView`)
///   stay two engines, each on this view's one layer.
/// - It takes no touch: its host does.
final class MediaCommentView: UIView {
    /// Who, or what, the comment comes from.
    enum Face: Equatable {
        /// An author: the initials, the picture over them.
        case person(monogram: String, url: URL?)
        /// No one: a glyph on the plate the initials stand on.
        case glyph(AppSymbol)
    }

    var role: MediaCommentRole {
        didSet { applyRole() }
    }

    /// THE app's avatar (#1308): the author's initials as a permanent floor,
    /// the picture dissolved over them when it lands.
    let avatarView: AvatarView
    /// Emotes ride the text: their players are the label's subviews, so they
    /// travel with a flight and cost nothing per frame.
    private let label = OutlinedCommentLabel()

    init(role: MediaCommentRole) {
        self.role = role
        avatarView = AvatarView(diameter: role.faceSide, size: .avatar)
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        // Always over the media, in white: the disc wears the dark
        // appearance's plate and ink whatever the app's.
        avatarView.overrideUserInterfaceStyle = .dark
        addSubview(avatarView)
        label.textColor = .white
        label.textAlignment = .left
        addSubview(label)
        applyRole()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func applyRole() {
        avatarView.setDiameter(role.faceSide)
        label.font = role.font
        label.numberOfLines = role.lines
        label.lineBreakMode = .byTruncatingTail
        setNeedsLayout()
    }

    /// The face and the text, each centred on the view's height: a second
    /// line grows the text both ways, and the face does not move.
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = role.faceSide
        avatarView.frame = CGRect(x: role.faceInset, y: (bounds.height - side) / 2, width: side, height: side)
        // The label is `inkMargin` bigger than the text's box all round: the
        // outline and the shadow are drawn past the letters, and a label
        // draws nothing outside its bounds.
        let margin = OutlinedText.inkMargin
        label.frame = CGRect(
            x: role.textX, y: 0, width: max(0, bounds.width - role.textX - role.trailingRoom), height: bounds.height
        ).insetBy(dx: -margin, dy: -margin)
    }

    /// Sets the text, its outline and the face. A missing url or pipeline
    /// leaves the initials, never an empty disc.
    func configure(text: String, face: Face, pipeline: ImagePipeline?, outline: OutlinedText.Outline) {
        label.outline = outline
        label.text = text
        switch face {
        case .person(let monogram, let url):
            avatarView.setMonogram(monogram)
            avatarView.setPicture(url, pipeline: pipeline)
        case .glyph(let symbol):
            avatarView.setPicture(image: Self.plate(with: symbol, side: role.faceSide))
        }
    }

    /// Back to the initials alone (the load cancelled), and no text: a
    /// recycled view never shows the previous author.
    func prepareForReuse() {
        avatarView.reset()
        label.text = nil
    }

    /// The text's opacity alone, for a comment that recedes and keeps its
    /// face ("No comments yet").
    var textLayer: CALayer { label.layer }

    /// The width that shows the text whole on one line.
    var fittingWidth: CGFloat {
        let text = label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        return role.width(forText: ceil(text.width))
    }

    /// `symbol` where an author's initials would be: their grey, their ink.
    private static func plate(with symbol: AppSymbol, side: CGFloat) -> UIImage {
        let glyph = symbol.image(role: .mark, AppSymbol.fixed(side * 0.45, weight: .semibold))?
            .withTintColor(Surface.avatarInitials, renderingMode: .alwaysOriginal)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            Surface.avatarInitialsGround.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            guard let glyph else { return }
            glyph.draw(at: CGPoint(x: (side - glyph.size.width) / 2, y: (side - glyph.size.height) / 2))
        }
    }

    #if DEBUG
    var debugLabel: OutlinedCommentLabel { label }
    #endif
}

/// The comment's text: white letters with the app's outline OUTSIDE their
/// shapes and its light shadow (`OutlinedText`), drawn into the label's own
/// picture, and only when the text or the outline changes. An `EmoteLabel`,
/// so its emotes play over it.
final class OutlinedCommentLabel: EmoteLabel {
    var outline = OutlinedText.outline(increasedContrast: false) {
        didSet { if outline != oldValue { setNeedsDisplay() } }
    }

    /// Where the text is drawn: the label's bounds less the ink's margin, so
    /// the layout, the truncation and the emotes are exactly a plain label's.
    override func emoteTextRect(forBounds bounds: CGRect) -> CGRect {
        bounds.insetBy(dx: OutlinedText.inkMargin, dy: OutlinedText.inkMargin)
    }

    override func drawText(in rect: CGRect) {
        let textRect = emoteTextRect(forBounds: rect)
        guard let context = UIGraphicsGetCurrentContext() else { return super.drawText(in: textRect) }
        OutlinedText.draw(in: context, rect: rect, outline: outline) {
            super.drawText(in: textRect)
        }
    }
}
