import CoreStorage
import DesignSystem
import UIKit

/// The speaker on the heard post (#2929, sound by choice): a tap mutes or
/// unmutes the map's sound, and the app remembers it (`SoundChoice`: an
/// adult's for their account on this device, a teen's for this launch).
///
/// ```
///   ╭──────────────╮
///   │  heard face  │
///    ╲    ╭──╮    ╱
///     ╰──╯(🔇)╰──╯   ← in the face's round badge's cut (#3046), centred
///         ╰──╯          below its bottom, capped at `MapFaceMark.seatCap`
/// ```
///
/// - **Where**: on the heard face, while a face is heard (playing or held),
///   in the seat its badge's cut makes (`MapSoundSeat`); none on a face
///   whose post has no sound.
/// - **Follows the face** frame by frame (`seat`, the canvas's answer):
///   the faces are drawn in Metal, so the speaker is a view over them, moved
///   on the display's clock while it shows — fading in as the face's badge
///   fades out in the same cut, by what the face draws.
/// - **The choice's changes** — a tap, a volume key, quiet hours — redraw
///   the glyph and reach the face heard (`onChange`).
@MainActor
final class MapSoundToggle {
    /// The heard face's seat in the map view, or nil (none heard, no seat,
    /// off the screen, the last frame stale).
    typealias Seat = () -> MapSoundSeat?

    let view = MapSoundToggleView()
    private let choice: SoundChoice
    private let seat: Seat
    private let onChange: (Bool) -> Void
    private var observation: StoreObservation?
    private var link: CADisplayLink?
    private var isWanted = false

    /// A seat smaller than this shows no speaker: its glyph would not read.
    static let smallestSeat: CGFloat = 12

    init(choice: SoundChoice, seat: @escaping Seat, onChange: @escaping (Bool) -> Void) {
        self.choice = choice
        self.seat = seat
        self.onChange = onChange
        view.setMuted(choice.isMuted)
        view.alpha = 0
        view.isHidden = true
        view.button.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .primaryActionTriggered)
        observation = choice.changes.observeOnMain { [weak self] muted in
            guard let self else { return }
            view.setMuted(muted)
            onChange(muted)
        }
    }

    /// The viewer's tap: the other way.
    func toggle() {
        choice.setMuted(!choice.isMuted)
    }

    /// Whether a face is heard: the speaker shows on it, or goes.
    func setFaceHeard(_ heard: Bool) {
        guard heard != isWanted else { return }
        isWanted = heard
        if heard {
            view.setMuted(choice.isMuted)
            startFollowing()
            follow()
        } else {
            stopFollowing()
        }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.view.alpha = heard ? 1 : 0
        }
    }

    private func startFollowing() {
        guard link == nil else { return }
        let link = CADisplayLink(target: MapSoundToggleTick(self), selector: #selector(MapSoundToggleTick.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stopFollowing() {
        link?.invalidate()
        link = nil
    }

    /// One frame: the speaker in its seat where it is drawn now, at the
    /// seat's size and share. No seat (a soundless face, a dot, a stale
    /// frame), or one too small, hides it.
    fileprivate func follow() {
        guard isWanted else { return stopFollowing() }
        let seat = seat()
        let shows = seat.map(Self.shows) ?? false
        view.isHidden = !shows
        guard shows, let seat else { return }
        view.center = seat.centre
        view.setSeat(diameter: seat.diameter, share: seat.share)
    }

    /// Whether `seat` shows a speaker: big enough, faded in at all. Pure.
    static func shows(_ seat: MapSoundSeat) -> Bool {
        seat.diameter >= smallestSeat && seat.share > 0.01
    }

}

/// The display link's target, weak: a toggle gone stops its link.
private final class MapSoundToggleTick: NSObject {
    weak var toggle: MapSoundToggle?
    init(_ toggle: MapSoundToggle) { self.toggle = toggle }
    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let toggle else { return link.invalidate() }
        toggle.follow()
    }
}

/// The heard face's speaker's seat in the map view (#3046): its round
/// badge's cut, centred below the face, its diameter, and how far the speaker
/// has faded in there, 0…1 (the badge's picture fading out as much).
struct MapSoundSeat: Equatable {
    let centre: CGPoint
    let diameter: CGFloat
    let share: CGFloat
}

/// The speaker's look: the badge's disc — the mark's grey ground, opaque
/// (`AvatarMarkCut.markColor`), in the face's cut — a white glyph — a mark
/// over media is filled (#2777) — and a 44-point target round it.
final class MapSoundToggleView: UIView {
    /// The touch target's side.
    static let target: CGFloat = 44
    /// The glyph's size over the seat's diameter: 12 pt in 28.
    static let glyphShare: CGFloat = 12 / 28

    let button = AppIconButton(style: .glyph, content: .symbol(MapSoundToggleView.symbol(muted: false)))
    private let disc = UIView()
    /// The seat's diameter now.
    private(set) var seatDiameter: CGFloat = 28

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.target, height: Self.target))
        disc.backgroundColor = AvatarMarkCut.markColor
        disc.isUserInteractionEnabled = false
        disc.layer.cornerCurve = .circular
        addSubview(disc)
        button.inkColor = .white
        button.symbolPointSize = 12
        button.followsContentSize = false
        button.symbolTransition = UISymbolContentTransition(.replace.offUp)
        addSubview(button)
        accessibilityElements = [button]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = seatDiameter
        disc.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        disc.layer.cornerRadius = side / 2
        button.frame = bounds
    }

    /// The seat it sits in: its disc as wide, its glyph at its share, both
    /// faded in by `share` — the badge's picture fading out under it.
    func setSeat(diameter: CGFloat, share: CGFloat) {
        let alpha = min(max(share, 0), 1)
        disc.alpha = alpha
        button.alpha = alpha
        guard abs(diameter - seatDiameter) >= 0.25 else { return }
        seatDiameter = diameter
        button.symbolPointSize = (diameter * Self.glyphShare).rounded()
        setNeedsLayout()
    }

    /// The glyph and the words for `muted`.
    func setMuted(_ muted: Bool) {
        let content = AppIconButton.Content.symbol(Self.symbol(muted: muted))
        if button.content != content { button.setContent(content, animated: window != nil) }
        button.accessibilityLabel = muted ? "Turn Sound On" : "Turn Sound Off"
        button.accessibilityValue = muted ? "Muted" : nil
    }

    static func symbol(muted: Bool) -> String {
        muted ? "speaker.slash.fill" : "speaker.wave.2.fill"
    }
}
