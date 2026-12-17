import DesignSystem
import MediaUI
import UIKit

// MARK: - Text face

/// The face a text-only post's marker wears: a centred SF Symbol on a neutral
/// ground. Deliberately built from the same square, ring and shadow as a media
/// pin, so the hero flight's frame-0 handshake and the cluster grid's collision
/// size stay exactly as they were and only the *face* differs.
///
/// The ground is OPAQUE, never a translucent tint: a marker sits on map tiles
/// of any colour, and a see-through card makes the glyph unreadable over a park
/// or a motorway.
///
/// It is also colourless. It was an accent wash, and a blue disc on a map is a
/// place, a route or a transit line before it is a post — and since the reveal
/// lends this colour to the whole page for the length of an opening, a tinted
/// marker painted the screen with it. The glyph keeps the accent; the ground
/// does not.
///
/// Colours are `UIColor`s, not `CGColor`s, so dark/light follows the trait
/// change on its own — the trap `PinCardView.ringView` needs a registration to
/// work around.
final class PinTextFaceView: UIView {
    /// The shape the floor clips itself to — SET BY THE CARD, not assumed.
    ///
    /// ⚠️ It was `min(width, height) / 2`, unconditionally. Right at 44x44,
    /// where the floor stands in for a text marker and must be a disc. Wrong
    /// everywhere else, and the text window (gone, #2988) was everywhere
    /// else: it laid the stand-in out at the WINDOW's frame, so the same view found
    /// itself 300pt wide by 700 tall and clipped to a 150pt radius — a vertical
    /// capsule, which is exactly what a viewer filmed. The card knows its own
    /// radius; the floor's job is to agree with it.
    var floorCornerRadius: CGFloat = 0 {
        didSet { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = floorCornerRadius
        // `.circular`, not `.continuous`: at a radius of half the side the
        // latter is a superellipse rather than a circle.
        layer.cornerCurve = .circular
        layer.masksToBounds = floorCornerRadius > 0
        // At the disc's foot, centred: the one place a plate this size stays
        // whole inside the circle.
        let side = Self.micBadgeSide
        micBadge.frame = CGRect(x: (bounds.width - side) / 2, y: bounds.height - side - 3, width: side, height: side)
    }

    /// The disc's opaque ground. Named for what it is now that it carries no
    /// tint — it was a translucent accent wash, and the name outlived it.
    private let disc = UIView()
    private let glyph = UIImageView()
    private let avatar = UIImageView()
    /// The bone while the author's face is on its way (#1505, the avatar
    /// contract): an author WITH a face never shows the glyph first.
    let faceBone = AvatarSkeletonView()
    /// The author's face is on its way: the glyph keeps out of sight.
    private var isAvatarPending = false
    /// A voice post's mark (#2208): a mic on a small plate at the disc's
    /// foot, over the glyph or the author's face — inside the circle, which
    /// clips.
    /// A plain plate holding the mic: not an image view of the face's own,
    /// whose two (the glyph and the author) the face swaps between.
    ///
    /// The same plate carries a showcase's megaphone (#2216): one glyph
    /// swapped, never another view on the face (`PinMarkerGeometryTests`).
    private let micBadge = UIView()
    private let micGlyph = UIImageView()
    static let micBadgeSide: CGFloat = 16
    private var showsVoiceMark = false
    private var showsChannelMark = false
    var wearsVoiceMark: Bool { !micBadge.isHidden && !showsChannelMark }
    var wearsChannelMark: Bool { !micBadge.isHidden && showsChannelMark }
    private static let micImage = AppSymbol.mic.image(role: .mark)?.withConfiguration(
        UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
    )
    private static let channelImage = AppSymbol.megaphone.image(role: .mark)?.withConfiguration(
        UIImage.SymbolConfiguration(pointSize: 8, weight: .bold)
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        // NEUTRAL, and a tone rather than a hue.
        //
        // It was an accent wash at 0.22 — the marker read as a blue disc, and a
        // blue disc on a map is a place, a route or a transit line before it is
        // a post. Worse for the reveal: the page wears this colour for the
        // length of the opening, so a tinted marker painted the whole screen in
        // it for a third of a second.
        //
        // `secondarySystemBackground` keeps the disc distinguishable from the
        // page it opens into — that difference is what makes the ground tween
        // visible at all — without asserting a colour.
        disc.backgroundColor = .secondarySystemBackground
        disc.frame = bounds
        disc.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        disc.isUserInteractionEnabled = false
        addSubview(disc)

        glyph.image = UIImage.symbol(named: PinCardView.textSymbolName)?
            .withConfiguration(UIImage.SymbolConfiguration(
                pointSize: PinCardView.textSymbolPointSize, weight: .semibold
            ))
        glyph.tintColor = .tintColor
        // Fills the disc exactly as `avatar` does, so the two are the same
        // shape and the swap is a change of picture rather than of layout.
        glyph.contentMode = .scaleAspectFill
        glyph.clipsToBounds = true
        glyph.frame = bounds
        glyph.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glyph.isUserInteractionEnabled = false
        addSubview(glyph)

        // Over the glyph, under the face it holds the place of.
        faceBone.frame = bounds
        faceBone.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        faceBone.isHidden = true
        addSubview(faceBone)

        // ABOVE the glyph, because it replaces it rather than decorating it: a
        // text post wearing its author's face says whose it is, and the symbol
        // is what is left when there is no face to show.
        avatar.contentMode = .scaleAspectFill
        avatar.clipsToBounds = true
        avatar.frame = bounds
        avatar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        avatar.isUserInteractionEnabled = false
        avatar.isHidden = true
        addSubview(avatar)

        micGlyph.image = Self.micImage
        micGlyph.contentMode = .center
        micGlyph.tintColor = .systemBackground
        micGlyph.frame = CGRect(x: 0, y: 0, width: Self.micBadgeSide, height: Self.micBadgeSide)
        micGlyph.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        micBadge.addSubview(micGlyph)
        micBadge.backgroundColor = UIColor.label.withAlphaComponent(0.8)
        micBadge.layer.cornerRadius = Self.micBadgeSide / 2
        micBadge.layer.cornerCurve = .circular
        micBadge.clipsToBounds = true
        micBadge.isUserInteractionEnabled = false
        micBadge.isHidden = true
        addSubview(micBadge)
    }

    func setVoiceMark(_ shown: Bool) {
        showsVoiceMark = shown
        applyMark()
    }

    func setChannelMark(_ shown: Bool) {
        showsChannelMark = shown
        applyMark()
    }

    /// The plate shows for either mark, the channel's glyph over the mic's.
    private func applyMark() {
        micGlyph.image = showsChannelMark ? Self.channelImage : Self.micImage
        micBadge.isHidden = !(showsVoiceMark || showsChannelMark)
        setNeedsLayout()
    }

    /// The author's face, or nil to fall back to the glyph.
    ///
    /// Nil is an ordinary answer and always will be in production until
    /// `RadarPin` carries an author (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`) —
    /// and it stays one afterwards, for an author who has no avatar.
    var avatarImage: UIImage? { avatar.image }

    func setAvatar(_ image: UIImage?) {
        avatar.image = image
        avatar.isHidden = image == nil
        if image != nil { isAvatarPending = false }
        glyph.isHidden = image != nil || isAvatarPending
    }

    /// An author face is on its way (its bone holds the place), or is no
    /// longer coming (the glyph again).
    func setAvatarPending(_ pending: Bool) {
        isAvatarPending = pending
        glyph.isHidden = avatar.image != nil || pending
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The glyph alone. The WASH stays: it is the disc's colour, and the colour
    /// is what the page is wearing on the other side of the hand-off.
    #if DEBUG
    /// The two things the disc can DRAW, by name — the ground it sits on is the
    /// container and is deliberately not one of them.
    var debugGlyph: UIView { glyph }
    var debugAvatar: UIView { avatar }
    #endif

    func setContentOpacity(_ alpha: CGFloat) {
        // ⚠️ BOTH, and for a long time it was only the glyph.
        //
        // The disc draws whichever of the two it has — the author's picture
        // when one has loaded, the fallback mark when none has. Fading one of
        // them is fading the content only in the case that happens to be
        // showing, which is the definition of a rule that works until it does
        // not.
        //
        // It did not, twice over. A TEXT marker's reveal kept the author's
        // photograph at full opacity while the ring, the cover and the glyph
        // all left. And an ICON marker BORROWS this disc as its container
        // (`PinCardView.setContentOpacity`) and asks for its content to be
        // silent — so a post with no media at all closed onto a photograph,
        // which is what was filmed and reported as impossible. It was the
        // AUTHOR's face, riding in on a channel that had never been told to
        // take it.
        glyph.alpha = alpha
        avatar.alpha = alpha
        micBadge.alpha = alpha
    }

    /// The disc's colour, for a page to wear while a reveal opened from this
    /// marker is running.
    ///
    /// One value rather than a composite now that the wash is opaque and
    /// neutral: what the marker shows IS this colour, and the page can simply
    /// be told it. (It was a hand-composited blend while the wash was a
    /// translucent tint — a page's `backgroundColor` is a single colour, and a
    /// translucent one there let the transition's dim through and read as dirty
    /// grey rather than as the marker.)
    static let ground: UIColor = .secondarySystemBackground
}
