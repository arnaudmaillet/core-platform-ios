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
/// - **What shows** is the faces' shader's (#3070, `MapSpeakerGlyphs`): the
///   speaker's glyph on the cut's own ground, faded by what the face draws —
///   one object with its cut, to the end of the face's shrink, never a disc
///   of its own laid over it. The muted state reaches it by `onChange`.
/// - **This** is its tap target and VoiceOver's element only: a clear 44-pt
///   button on the heard face's seat (`MapSoundSeat`), moved with each frame
///   the map draws (`MapFacesScene.onFrame`) — a still map draws none, and its
///   target stays (#3128); none on a face whose post has no sound.
/// - **The choice's changes** — a tap, a volume key, quiet hours — reach the
///   face heard and the glyph (`onChange`).
@MainActor
final class MapSoundToggle {
    /// The heard face's seat in the map view, or nil (none heard, no seat,
    /// off the screen), in the last frame the map drew.
    typealias Seat = () -> MapSoundSeat?

    let view = MapSoundToggleView()
    private let choice: SoundChoice
    private let seat: Seat
    private let onChange: (Bool) -> Void
    private var observation: StoreObservation?
    private var isWanted = false

    /// A seat smaller than this takes no tap: its glyph would not read.
    static let smallestSeat: CGFloat = 12

    init(choice: SoundChoice, seat: @escaping Seat, onChange: @escaping (Bool) -> Void) {
        self.choice = choice
        self.seat = seat
        self.onChange = onChange
        view.setMuted(choice.isMuted)
        view.isHidden = true
        view.button.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .primaryActionTriggered)
        observation = choice.changes.observeOnMain { [weak self] muted in
            guard let self else { return }
            view.setMuted(muted)
            onChange(muted)
        }
    }

    /// Whether the sound is muted now: the glyph the faces draw.
    var isMuted: Bool { choice.isMuted }

    /// The viewer's tap: the other way.
    func toggle() {
        choice.setMuted(!choice.isMuted)
    }

    /// Whether a face is heard: the target follows its seat, or goes at once
    /// — what shows is the face's own, which fades with it (#3070).
    func setFaceHeard(_ heard: Bool) {
        guard heard != isWanted else { return }
        isWanted = heard
        if heard {
            view.setMuted(choice.isMuted)
            follow()
        } else {
            view.isHidden = true
        }
    }

    /// One frame: the target on its seat where it is drawn now. No seat (a
    /// soundless face, a dot), or one too small, hides it.
    func follow() {
        guard isWanted else { return }
        let seat = seat()
        let shows = seat.map(Self.shows) ?? false
        view.isHidden = !shows
        guard shows, let seat else { return }
        view.center = seat.centre
    }

    /// Whether `seat` takes a tap: big enough, its speaker faded in at all.
    /// Pure.
    static func shows(_ seat: MapSoundSeat) -> Bool {
        seat.diameter >= smallestSeat && seat.share > 0.01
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

/// The speaker's target (#3070): a clear 44-point button — the glyph and
/// its disc are the faces' shader's (`MapSpeakerGlyphs`) — with its words
/// for VoiceOver.
final class MapSoundToggleView: UIView {
    /// The touch target's side.
    static let target: CGFloat = 44

    let button = UIButton(type: .custom)

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.target, height: Self.target))
        button.frame = bounds
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(button)
        accessibilityElements = [button]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The words for `muted`.
    func setMuted(_ muted: Bool) {
        button.accessibilityLabel = muted ? "Turn Sound On" : "Turn Sound Off"
        button.accessibilityValue = muted ? "Muted" : nil
    }

    /// The glyph's symbol for `muted` (`MapSpeakerGlyphs` draws it).
    static func symbol(muted: Bool) -> String {
        (muted ? AppSymbol.speakerSlash : .speaker).name(role: .overMedia)
    }
}
