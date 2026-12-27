import DesignSystem
import UIKit

/// The sound's record IN Liquid Glass (#1150): the cover is the glass's
/// content, not a picture laid on a glass button.
///
/// ```
///   SoundRecordGlass
///   └─ glass (UIVisualEffectView, UIGlassEffect, capsule)
///        contentView
///        └─ cover (the record — turns, `setRecordSpinning`)
/// ```
///
/// Before, the cover was a plain subview of a glass `UIButton`: UIKit drew
/// the glass as the button's background and an opaque picture inside a 5 pt
/// ring over it (the owner, on a device: "laid on top of it rather than
/// inside it"). No muted state since #1931: the sound follows the device.
///
/// Shared by the column's sound bubble and the composer's sound slot, so the
/// two read alike. It takes no touch: its host — a button — keeps the tap,
/// the hold and VoiceOver, and hands its highlight to `setPressed(_:)`, which
/// moves the glass and the record as one.
///
/// BARE (#3143, `bare`): the cover alone, with no glass around it, for a host
/// whose content stands on the media with no ground of its own.
///
/// ⚠️ The glass materializes on first window attach, like the app's other
/// glass buttons (`SnapRailBoostButton`); and it never gets a
/// `backgroundColor` — glass paints it (`glass-paints-background-color`).
public final class SoundRecordGlass: UIView {
    /// The record: the cover's picture.
    public let cover = UIImageView()
    private let glass = UIVisualEffectView(effect: nil)
    /// Holds the record inside the glass, so the record can fade while the
    /// glass stands (#1929). The cover's own alpha is its loading ladder's.
    private let coverHolder = UIView()
    /// The glass's thickness around the record, at least.
    public static let rim: CGFloat = 3
    /// The record's side: a bubble's face size (`AvatarImageView
    /// .bubbleDiameter`), centred in the glass, so the cover reads at the
    /// composer avatar's and the author pill's size. nil: the glass less its
    /// rim — the sound sheet's large record.
    public var coverSide: CGFloat? = AvatarImageView.bubbleDiameter {
        didSet { setNeedsLayout() }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        glass.cornerConfiguration = .capsule()
        glass.clipsToBounds = true
        addSubview(glass)

        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        coverHolder.isUserInteractionEnabled = false
        glass.contentView.addSubview(coverHolder)
        coverHolder.addSubview(cover)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Whether the record wears its own glass. Off in the page's action
    /// column (#1872), whose bubble is the column's one glass.
    public var drawsGlass = true

    /// The cover with no glass (#3143): the picture itself, in a thin light
    /// outline that keeps a dark cover visible on a dark ground.
    public enum Bare: Equatable, Sendable {
        /// The app's rounded tile, as the map's media (#3151). It never turns.
        case tile
        /// Round, turning while the sound plays (`setSpinning`).
        case record

        /// The cover's side.
        public static let side: CGFloat = 36
        static let outlineWidth: CGFloat = 0.7
        static let outline = UIColor(white: 1, alpha: 0.35)

        /// Its outline: the picture's mask, and its thin line's path.
        var shape: AvatarShape {
            switch self {
            case .tile: .roundedTile
            case .record: .circle
            }
        }
    }

    private let bareOutline = AvatarShapeOutline(color: Bare.outline, width: Bare.outlineWidth)

    /// The bare cover's shape; nil, the record in its glass (`drawsGlass`).
    public var bare: Bare? {
        didSet {
            guard bare != oldValue else { return }
            applyBare()
        }
    }

    private func applyBare() {
        // ⚠️ The glass clips its content to a capsule: a tile's corners
        // stand outside it.
        glass.clipsToBounds = bare == nil
        glass.cornerConfiguration = bare == nil ? .capsule() : .uniformCorners(radius: .fixed(0))
        if bare == .tile { cover.layer.removeRecordSpin() }
        applyGlass()
        setNeedsLayout()
    }

    private func applyGlass() {
        guard bare == nil else {
            if glass.effect != nil { glass.effect = nil }
            return
        }
        guard drawsGlass, window != nil, glass.effect == nil else { return }
        glass.effect = UIGlassEffect(style: .regular)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        applyGlass()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        coverHolder.frame = bounds
        let rimmed = bare == nil ? bounds.insetBy(dx: Self.rim, dy: Self.rim) : bounds
        let wanted = bare == nil ? coverSide ?? rimmed.width : Bare.side
        let side = min(wanted, rimmed.width, rimmed.height)
        cover.frame = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        // The corner under the mask, so a copy that drops it keeps the shape.
        cover.layer.cornerRadius = (bare?.shape ?? .circle).cornerRadius(side: side)
        cover.layer.cornerCurve = .circular
        bareOutline.apply(bare?.shape, to: cover)
    }

    /// The press: the glass and the record grow together, and settle back.
    func setPressed(_ pressed: Bool) {
        UIView.animate(
            withDuration: pressed
                ? MotionPace.duration(of: .feedback, .arriving, today: 0.18) : MotionPace.duration(of: .element, .arriving, today: 0.35),
            delay: 0,
            usingSpringWithDamping: pressed ? 1 : 0.6, initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.transform = pressed ? CGAffineTransform(scaleX: 1.08, y: 1.08) : .identity
        }
    }

    /// The record's opacity inside the glass, which never fades (#1929).
    var recordAlpha: CGFloat {
        get { coverHolder.alpha }
        set { coverHolder.alpha = newValue }
    }

    /// Turns the record while the post plays audibly; Reduce Motion stills
    /// it, and a bare tile (#3143) never turns.
    public func setSpinning(_ spinning: Bool) {
        guard bare != .tile else { return }
        cover.layer.setRecordSpinning(spinning, reducesMotion: MotionPreference.reducesMotion)
    }

    public var isSpinning: Bool {
        cover.layer.animation(forKey: CALayer.recordSpinKey) != nil && cover.layer.speed != 0
    }
}
