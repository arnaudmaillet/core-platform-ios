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
///   │          (🔇)│  ← 28 pt disc, the face's bottom-trailing corner
///   ╰──────────────╯
/// ```
///
/// - **Where**: on the halo's face, while a face is heard (playing or held).
///   Under the map MVP flag the issue puts it on the heard pill (#2925),
///   which does not exist yet: that piece moves `view` there.
/// - **Follows the face** frame by frame (`frame`, the canvas's answer):
///   the faces are drawn in Metal, so the speaker is a view over them, moved
///   on the display's clock while it shows.
/// - **The choice's changes** — a tap, a volume key, quiet hours — redraw
///   the glyph and reach the face heard (`onChange`).
@MainActor
final class MapSoundToggle {
    /// The heard face's drawn frame in the map view and its corner, or nil
    /// (none heard, off the screen, the last frame stale).
    typealias FaceFrame = () -> (frame: CGRect, corner: CGFloat)?

    let view = MapSoundToggleView()
    private let choice: SoundChoice
    private let faceFrame: FaceFrame
    private let onChange: (Bool) -> Void
    private var observation: StoreObservation?
    private var link: CADisplayLink?
    private var isWanted = false

    /// The disc's side, and its margin inside the face.
    static let disc: CGFloat = 28
    static let margin: CGFloat = 6
    /// A face smaller than this wears no speaker: it would cover it.
    static let smallestFace: CGFloat = 56

    init(choice: SoundChoice, faceFrame: @escaping FaceFrame, onChange: @escaping (Bool) -> Void) {
        self.choice = choice
        self.faceFrame = faceFrame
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

    /// One frame: the speaker on the face where it is drawn now. A stale
    /// frame keeps it where it was; no face, or one too small, hides it.
    fileprivate func follow() {
        guard isWanted else { return stopFollowing() }
        guard let face = faceFrame() else { return }
        let fits = min(face.frame.width, face.frame.height) >= Self.smallestFace
        view.isHidden = !fits
        guard fits else { return }
        view.center = Self.centre(in: face.frame, corner: face.corner)
    }

    /// The disc's centre inside `frame`, a rounded rectangle of `corner`:
    /// on the bottom-trailing corner's diagonal, `margin` in from its edge —
    /// in the corner's arc for a round face, in the corner for a square one.
    /// Pure.
    static func centre(in frame: CGRect, corner: CGFloat) -> CGPoint {
        let half = disc / 2
        let corner = min(max(corner, 0), min(frame.width, frame.height) / 2)
        let reach = corner - margin - half
        guard reach > 0 else {
            return CGPoint(x: frame.maxX - margin - half, y: frame.maxY - margin - half)
        }
        let diagonal = reach * CGFloat(0.5).squareRoot()
        return CGPoint(x: frame.maxX - corner + diagonal, y: frame.maxY - corner + diagonal)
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

/// The speaker's look: a dark disc over the media, a white glyph — a mark
/// over media is filled (#2777) — and a 44-point target round it.
final class MapSoundToggleView: UIView {
    /// The touch target's side.
    static let target: CGFloat = 44

    let button = AppIconButton(style: .glyph, content: .symbol(MapSoundToggleView.symbol(muted: false)))
    private let disc = UIView()

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.target, height: Self.target))
        disc.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        disc.isUserInteractionEnabled = false
        disc.layer.cornerRadius = MapSoundToggle.disc / 2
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
        let side = MapSoundToggle.disc
        disc.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        button.frame = bounds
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
