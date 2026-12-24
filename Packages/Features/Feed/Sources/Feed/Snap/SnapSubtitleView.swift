import DesignSystem
import MediaCore
import UIKit

/// The subtitle zone: semantic comments rendered one at a time, directly
/// above the reaction band — a PERSISTENT subtitle track. The first cue
/// fades in; from then on the row stays pinned at full opacity and every
/// cue holds until the timeline delivers its successor, which replaces it
/// as an instant swap on the same row (a hard cut). Nothing ever
/// fades out into an empty zone mid-watch: the row leaves the screen only
/// when the page deactivates (swipe away, playback stops) or the cell is
/// recycled.
///
/// # Look
/// The media comments' one row (`MediaCommentView`, #3151): a 28 pt face and
/// white letters straight over the picture, on two lines at most, with the
/// danmaku's outline and light shadow. No ground, no blur, no count (the
/// comments button carries it). One typographic tier below the caption
/// (footnote vs the caption's body): the caption is the post's voice and
/// stays dominant; the faces stack on the caption's leading axis, one column
/// up the page. The face holds the zone's centre, so it does not move when a
/// cue takes a second line: the text grows both ways around it.
///
/// # Engine
/// One `CAKeyframeAnimation` on the row's `opacity` per cue segment, used as
/// the pacing clock — deliberately no timers: the band's device triage proved
/// wall-clock cadence desyncs from the layer clock under percent-driven
/// transitions. Persistence is built from the fill-forwards handoff: every
/// segment ends AT full opacity and is NOT removed on completion, so the
/// row stays clamped visible while the completion swaps the next cue's
/// face and text on it and replaces the animation on the same key in
/// one transaction. No frame can fall back to the invisible model value —
/// the row is continuous by construction, and the swap is a single-frame
/// refresh under a perfectly stable container. Steady state costs the
/// compositor one row; the main thread is touched once per handoff to
/// rasterize the next text, its outline and shadow included.
///
/// # Timing seam
/// Display duration is "until the next cue arrives", never a decay of its
/// own. Cues carry an optional playback-timeline anchor (`SubtitleCue.at`),
/// unused today: v1 paces arrivals evenly (`cueInterval` from activation),
/// which is also the permanent fallback for image posts (no timeline).
/// When the API delivers timestamps, arrivals move onto the player clock;
/// this view keeps rendering "the current cue" either way.
///
/// # Lifecycle
/// Visibility-scoped (the band's seam, plus the settle backstop for
/// foregrounding): the persistent row is static content between handoffs,
/// so a page dragged partway in must show its zone riding the cell like
/// the caption — not pop it in after settle. Entrances split on who moved
/// first: a page that already owns its cues (prefetched at dequeue, or a
/// revisit) presents INSTANTLY; cues that land while the page is already
/// on screen announce themselves with the lead-in + fade. Hard stop/start
/// with a generation counter (the band's doctrine): deactivation removes
/// animations — filled segments included — and the model opacity parked at
/// 0 means backgrounding (which strips CA animations) hides the zone
/// rather than stranding a row. Fade-only motion, so the zone stays on
/// under Reduce Motion even while the conveyor hides.
final class SnapSubtitleView: UIView {
    /// The first appearance only — handoffs between cues are hard cuts.
    /// ⚠️ A tenth of a second read as a pop on a device (filmed 25 September
    /// 2026: the pill was there from one frame to the next at 20 fps); this
    /// is the length a viewer sees as a fade.
    static let fadeDuration: TimeInterval = 0.30
    /// Dark lead-in between activation and the first cue, so the zone
    /// doesn't pop the instant the page settles.
    static let leadInDelay: TimeInterval = 0.35
    /// v1 even pacing: how often "the next cue arrives" while cues carry no
    /// timeline anchors. This is the successor's arrival cadence, NOT an
    /// expiry — a cue is never taken down, only replaced.
    static let cueInterval: TimeInterval = 3.5

    private var cues: [SubtitleCue] = []
    private var nextIndex = 0
    /// Mirrors the owning cell's settled-active state; content may arrive
    /// before or after it, so both paths funnel into `startIfNeeded`.
    private var isActive = false
    private var isCycling = false
    /// Whether the running cycle began INSTANTLY: the page owned its cues
    /// when it came on screen, which is when the flight's replica showed the
    /// same first cue (#2002).
    private var cycleStartedInstantly = false
    /// When the running cycle's fade entrance ends — zero for an instant
    /// one. A landing within it lets the entrance finish (`replayEntrance`).
    private var entranceEndsAt: CFTimeInterval = 0
    /// The clock entrances are timed on. Tests.
    var now: () -> CFTimeInterval = CACurrentMediaTime
    /// Invalidates stale CA completions across stops — completions fire even
    /// for removed animations, and a stale one must not advance a cycle a
    /// newer owner already reset.
    private var generation = 0
    /// One persistent row: hard cuts swap the face and the text on it, so
    /// there is nothing to double-buffer. A cue segment touches its one layer:
    /// face and letters come and go as a unit.
    private let row = MediaCommentView(role: .stream)
    /// The pipeline avatars load through.
    private var imagePipeline: ImagePipeline?
    /// Increased Contrast, read at each cue: the outline is drawn into the
    /// text's picture. A test sets it.
    var increasesContrast: () -> Bool = { UIAccessibility.isDarkerSystemColorsEnabled }
    /// The zone's height past its two lines of text. The caption's side is
    /// measured from it: it stays what it was with a ground (#3151).
    private static let verticalRoom: CGFloat = 12

    /// A tap landed anywhere in the zone (the face, the text, or the slack
    /// around them) — the comments engagement's entry point on posts with
    /// semantic cues. The zone's fixed two-line slot doubles as the thumb
    /// target, comfortably larger than the text alone; the chrome lists the
    /// zone in `interactionRoots` so the cell's play/pause arbitration
    /// yields, and a hidden zone (below the cue gate) receives no touches.
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Comments"
        row.layer.opacity = 0
        row.frame = bounds
        row.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(row)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: SnapSubtitleView, _) in
            self.row.role = .stream
            self.invalidateIntrinsicContentSize()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func handleTap() {
        onTap?()
    }

    /// A fixed two-line slot: the zone's geometry is content-independent, so
    /// cue arrival, length, or absence can never move anything around it —
    /// and the flight replica (which never receives cues) occupies identical
    /// space by construction.
    override var intrinsicContentSize: CGSize {
        CGSize(
            width: UIView.noIntrinsicMetric,
            height: ceil(UIFont.appFont(forTextStyle: .footnote).lineHeight * 2) + Self.verticalRoom
        )
    }

    /// What the slot keeps under a face, which stands at its centre (#3157).
    var roomUnderFace: CGFloat { (intrinsicContentSize.height - row.role.faceSide) / 2 }

    // MARK: - Content & lifecycle

    /// Replaces the wrap-around cue list. Empty (post below the engagement
    /// gate, or nothing loaded yet) hides the zone. Re-applying an identical
    /// list is a no-op so cache re-emissions don't restart the cycle.
    ///
    /// ⚠️ A STREAM ON SHOW JOINS, it never restarts (#2759): when every cue
    /// it had is still there, the newcomers join the cycle where it stands;
    /// `upNext` — the viewer's own comment, just posted — cuts in at once.
    func setCues(_ newCues: [SubtitleCue], upNext: String? = nil) {
        guard newCues != cues else { return }
        if isCycling, !cues.isEmpty, Set(cues.map(\.id)).isSubset(of: Set(newCues.map(\.id))) {
            let comingID = cues[nextIndex % cues.count].id
            cues = newCues
            if let upNext, let index = newCues.firstIndex(where: { $0.id == upNext }) {
                stopCycle()
                nextIndex = index
                startIfNeeded(fadingIn: false)
            } else {
                nextIndex = newCues.firstIndex { $0.id == comingID } ?? 0
            }
            return
        }
        stopCycle()
        cues = newCues
        nextIndex = 0
        isHidden = newCues.isEmpty
        // Content landing under the user's eyes announces itself with the
        // fade entrance.
        startIfNeeded(fadingIn: true)
    }

    /// The pipeline cue author avatars load through — set at configure,
    /// before any cue arrives (see `SnapChromeView.setImagePipeline`).
    func setImagePipeline(_ pipeline: ImagePipeline) {
        imagePipeline = pipeline
    }

    /// Follows the owning page's visibility (the band's seam): a page
    /// dragged partway in is already showing its zone — see the class doc.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            // A page that already owns its cues (prefetched at dequeue, or
            // a revisit) presents the current cue INSTANTLY: during a swipe
            // the row is static content riding the cell, like the caption
            // — an entrance fade here would read as the pop-in this seam
            // exists to prevent.
            startIfNeeded(fadingIn: false)
        } else {
            stopCycle()
        }
    }

    /// A flight has landed on this page: the comment it set under a hidden
    /// chrome enters now, with its lead-in and fade, on the cue it was
    /// showing.
    ///
    /// ⚠️ NOT WHEN THE REPLICA CARRIED IT (#2002): a page that owned its cues
    /// when it came on screen read them from the same warm as the flight's
    /// replica, which showed the first one from its first frame. The row
    /// is already there, the same cue, so it stays: an entrance here would
    /// be a fade-out-and-in of what the flight just showed. Only cues that
    /// landed during the flight (a cold open) enter now.
    ///
    /// ⚠️ AND NOT WHILE THEIR ENTRANCE STILL RUNS (#2002, the owner's
    /// device): cues that landed late in the flight start their fade under
    /// the hidden chrome, and the landing caught it part way — the row
    /// showed, went to nothing, and came back after the lead-in, a blink
    /// (traced: cues at +86 ms, the landing 414 ms later, mid-fade). That
    /// entrance simply finishes on screen; only one already over, unseen,
    /// is played again.
    func replayEntrance() {
        guard isActive, !cues.isEmpty, !cycleStartedInstantly, now() >= entranceEndsAt else { return }
        stopCycle()
        nextIndex = (nextIndex + cues.count - 1) % cues.count
        startIfNeeded(fadingIn: true)
    }

    /// Clears cue content and state (cell reuse).
    func reset() {
        stopCycle()
        cues = []
        nextIndex = 0
        isActive = false
        isHidden = true
        row.prepareForReuse()
    }

    #if DEBUG
    /// Bumped by every stop of the cycle: a page whose row kept its cue
    /// reads the same value before and after (#1798).
    var debugGeneration: Int { generation }
    /// Whether the row cycles its cues now.
    var debugIsCycling: Bool { isCycling }
    /// The cue the row shows now.
    var debugShownCue: String? { row.debugLabel.attributedText?.string }
    /// The one row. Tests.
    var debugRow: MediaCommentView { row }
    #endif

    private func startIfNeeded(fadingIn: Bool) {
        guard isActive, !cues.isEmpty, !isCycling else { return }
        isCycling = true
        cycleStartedInstantly = !fadingIn
        entranceEndsAt = fadingIn ? now() + Self.leadInDelay + Self.fadeDuration : 0
        presentNextCue(fadingIn: fadingIn)
    }

    private func stopCycle() {
        generation += 1
        isCycling = false
        row.layer.removeAllAnimations()
        row.layer.opacity = 0
    }

    private func presentNextCue(fadingIn: Bool) {
        guard isActive, !cues.isEmpty else {
            isCycling = false
            return
        }
        let index = nextIndex % cues.count
        nextIndex = (index + 1) % cues.count
        // On a handoff (`fadingIn == false`) the predecessor's filled
        // segment is still clamping the row at full opacity, so setting the
        // cue here IS the hard cut: same row, new author and new line, one
        // frame. Never the previous author under the new cue (the avatar cuts
        // on a new picture), and a late fetch for an earlier one lands nowhere.
        let cue = cues[index]
        row.configure(
            text: cue.text, face: .person(monogram: cue.monogram, url: cue.avatarURL), pipeline: imagePipeline,
            outline: OutlinedText.outline(increasedContrast: increasesContrast())
        )

        let expected = generation
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.generation == expected else { return }
            self.presentNextCue(fadingIn: false)
        }
        // The model opacity stays 0 forever: if the system strips the
        // animations (backgrounding), the row is invisible — never a
        // stranded comment. Adding on the same key atomically replaces the
        // filled predecessor in this same commit, so a handoff never
        // exposes that model value in between.
        row.layer.opacity = 0
        row.layer.add(Self.segmentAnimation(fadingIn: fadingIn), forKey: "subtitle-cue")
        CATransaction.commit()
    }

    /// One cue's opacity segment. `fadingIn` opens with the lead-in + ramp
    /// (content announcing itself); otherwise the segment is a flat clamp
    /// at 1 — the shape shared by hard-cut handoffs and instant entrances
    /// alike. Every segment ends AT full opacity and fills forwards,
    /// because a cue's exit does not exist: it is only ever replaced by
    /// its successor (or torn down with the page). The animation's end is
    /// nothing but the successor's arrival clock.
    /// Internal (not private) so tests can pin the envelope shapes.
    static func segmentAnimation(fadingIn: Bool) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        if fadingIn {
            let total = leadInDelay + fadeDuration + cueInterval
            animation.values = [0, 0, 1, 1]
            animation.keyTimes = [
                0,
                leadInDelay / total,
                (leadInDelay + fadeDuration) / total,
                1,
            ].map { NSNumber(value: $0) }
            animation.duration = total
        } else {
            animation.values = [1, 1]
            animation.keyTimes = [0, 1]
            animation.duration = cueInterval
        }
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        return animation
    }
}
