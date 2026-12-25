import LaunchArguments
import MediaPlayback
import QuartzCore
import UIKit

/// The viewer's hand on a post page's clip, and the clip's position fed back
/// to the media bar — moved out of `SnapFeedCell` (#857).
///
/// What it owns:
/// - the tap toggle, and the reasons the clip holds for (`Hold`): a finger, the
///   sound sheet, a voice;
/// - the playhead feed: a display link that publishes the watched clip's
///   position while the page is active on a clip (`onPlayhead`);
/// - the scrub: exact seeks under the thumb, the pause while it drags and the
///   resume once the seeks have landed, and the preview frame above it.
///
/// What it does NOT own, and why: starting, warming, parking, donating,
/// adopting and reclaiming the page's player stay out of it — a carousel's
/// in `SnapCarouselPlayback`, a single clip's start and stop in
/// `SnapPageClipStart` and the flight's handoff in `SnapFlightHandoff`
/// (#2521). Those move players and pool loans between the page, a hero
/// flight's card and the grid tile, and their order is the whole of their
/// correctness.
///
/// Every call works on the WATCHED surface, asked of `surface` each time:
/// the card re-points it at every landing, reclaim and page turn, so a
/// surface captured once would go stale. Gates that read the page's own
/// layout (the tap territory, the engagement, whether the page plays video
/// at all) stay with the cell, which asks them first.
///
/// Tested without a screen against a real pool (`SnapCellPlaybackTests`).
@MainActor
final class SnapCellPlayback: NSObject {
    /// The pool the page plays through — the cell's `videoPlayback`.
    var pool: VideoPlaybackController?
    /// The watched surface (`mediaCard.renderView`), or nil once the page is
    /// gone.
    private let surface: () -> VideoRenderView?
    /// Whether the page is the active one.
    private let isActive: () -> Bool

    /// The playhead to draw: a fraction (nil when there is none to report)
    /// and the clip's length in seconds — `SnapChromeMediaStrip.setMediaPlayhead`.
    var onPlayhead: ((Double?, Double) -> Void)?
    /// The watched clip is loading — its length not known yet, or its player
    /// stalled — past a short grace (#1537): the bar shows its pulse.
    var onLoading: ((Bool) -> Void)?
    /// When the clip started waiting (no length, or stalled), nil while it plays.
    private var waitingSince: CFTimeInterval?
    /// What `onLoading` last said.
    private var reportedLoading = false

    /// How long a clip whose length is unknown waits before the pulse shows:
    /// a page joining a playing tile knows it at once, and must not flash it.
    nonisolated static let unknownLengthGrace: CFTimeInterval = 0.15
    /// How long a stalled clip waits before the pulse shows (the owner's ~0.5 s).
    nonisolated static let stallGrace: CFTimeInterval = 0.5

    /// Whether the bar shows the loading pulse: the clip has been waiting
    /// (`waitingFor`, nil when it is not) past the grace for its kind. Pure,
    /// for tests.
    nonisolated static func isLoading(waitingFor elapsed: CFTimeInterval?, lengthKnown: Bool) -> Bool {
        guard let elapsed else { return false }
        return elapsed >= (lengthKnown ? stallGrace : unknownLengthGrace)
    }
    /// The scrub card is waiting for a frame, or has stopped waiting.
    var onScrubPreviewLoading: ((Bool) -> Void)?
    /// The scrub card's frame has landed.
    var onScrubPreviewPicture: ((CGImage) -> Void)?

    #if DEBUG
    /// The collection page the viewer is on, for the `-media-log` traces.
    var debugCurrentPage: () -> Int = { 0 }
    /// The post the page shows, for the same traces (#1532).
    var debugPostID: () -> String = { "?" }

    /// A trace line naming the page's post and the surface it reads.
    private func traceFeed(_ event: String) {
        guard LaunchArgument.mediaLog.isPassed() else { return }
        let view = surface()
        print(String(format: "[page-play] %.3f ", CACurrentMediaTime()) + "\(event) post=\(debugPostID()) surface=\(view.map { String(UInt(bitPattern: ObjectIdentifier($0).hashValue), radix: 16) } ?? "nil") feed=\(String(UInt(bitPattern: ObjectIdentifier(self).hashValue), radix: 16))")
    }
    #endif

    init(surface: @escaping () -> VideoRenderView?, isActive: @escaping () -> Bool) {
        self.surface = surface
        self.isActive = isActive
        super.init()
    }

    // MARK: - The reasons to hold

    /// Why a clip that would play stands still, on its last frame.
    ///
    /// ⚠️ A SET, NOT A FLAG EACH (#3173, #3175). Each reason used to remember
    /// its own resume, so two at once undid each other: a finger lifted during
    /// a voice started the clip under it. The clip plays when NO reason is left,
    /// whatever the order they leave in. The app standing inactive is one more,
    /// held a level below, by the pool: it holds every clip of the app.
    enum Hold: Hashable {
        /// A finger rests on the picture.
        case finger
        /// The sound sheet's own track plays, or a post opened from it.
        case sheet
        /// A voice speaks, or a take records.
        case voice
    }

    private(set) var holds: Set<Hold> = []
    /// The clip played, or was to start by itself, when a reason held it: it
    /// plays once none is left.
    ///
    /// ⚠️ Recorded rather than assumed. A clip the viewer had ALREADY paused by
    /// tapping must not start playing because a later hold ended on it — the
    /// release undoes the hold, and nothing else.
    private(set) var owesPlay = false

    /// Holds the clip for `reason`. A voice's hold takes the sound out first,
    /// unless a microphone is about to open (`atOnce`).
    func hold(_ reason: Hold, on view: VideoRenderView? = nil, atOnce: Bool = false) {
        guard let pool, let view = view ?? surface() else { return }
        holds.insert(reason)
        // Only a clip that runs is owed anything.
        guard pool.isPaused(in: view) == false else { return }
        owesPlay = true
        if reason == .voice, !atOnce { pool.hold(view) } else { pool.setPaused(true, in: view) }
        traceViewerPlayback("hold \(reason)", paused: true)
    }

    /// `reason` is over: the clip plays if it was the last one, and if it
    /// played before.
    func release(_ reason: Hold) {
        guard holds.remove(reason) != nil, holds.isEmpty, owesPlay else { return }
        owesPlay = false
        guard let pool, let view = surface() else { return }
        if reason == .voice { pool.resume(view) } else { pool.setPaused(false, in: view) }
        traceViewerPlayback("release \(reason)", paused: false)
    }

    /// A call, Siri or the headphones ended the voice: the clip stays where it
    /// is until the viewer plays it. Returns whether it would have played.
    func voiceEndedByInterruption() -> Bool {
        holds.remove(.voice)
        defer { owesPlay = false }
        return owesPlay
    }

    /// Forgets the play owed: the page is no longer the one playing, or its post
    /// turned unavailable (#1409).
    func forgetOwedPlay() { owesPlay = false }

    /// ⚠️ EVERY DOOR THAT STARTS THE CLIP BY ITSELF — the page arriving, a
    /// carousel's turn, a flight landing — comes through here, or through
    /// `settleHolds` once it has bound a player: what starts by itself never
    /// cuts what a person started (#3173). Held, the clip stands on its frame
    /// and is owed its play. Returns whether there was a player.
    func startByItself(in view: VideoRenderView) -> Bool {
        guard let pool else { return false }
        askTheFloor()
        guard !holds.isEmpty else { return pool.setPaused(false, in: view) }
        guard pool.hasPlayer(in: view) else { return false }
        if pool.isPaused(in: view) == false { pool.setPaused(true, in: view) }
        owesPlay = true
        return true
    }

    /// The clip was just started in `view`: held at once if there is a reason to.
    func settleHolds(in view: VideoRenderView) {
        askTheFloor()
        guard !holds.isEmpty, let pool, pool.isPaused(in: view) == false else { return }
        pool.setPaused(true, in: view)
        owesPlay = true
    }

    /// A page that arrives during a voice was not told of it.
    private func askTheFloor() {
        if pool?.feedSound.voiceHoldsFloor == true { holds.insert(.voice) } else { holds.remove(.voice) }
    }

    // MARK: - The viewer's hand

    /// Toggles the watched clip. Returns whether it is now paused, nil when
    /// there is no pool to ask, or during a take.
    ///
    /// ⚠️ A CLIP THAT HOLDS IS PLAYED BY A TAP, never paused by it (#3173): the
    /// viewer sees a still picture and asks for it. A voice gives way, keeping
    /// its place; a take does not.
    func toggle() -> Bool? {
        guard let pool, let view = surface() else { return nil }
        if !holds.isEmpty {
            // The voice, or the sound sheet's own track: whoever has the sound.
            guard pool.feedSound.focus.takeForMedia() else { return nil }
            holds = []
            owesPlay = false
            if pool.isPaused(in: view) != false { pool.resume(view) }
            traceViewerPlayback("tap over a hold", paused: false)
            return false
        }
        let paused = pool.togglePlayback(in: view)
        traceViewerPlayback("tap", paused: paused)
        return paused
    }

    /// The finger went down and stayed: stops the clip, but only one that is
    /// running.
    func beginHold() { hold(.finger) }

    /// The hold ended: resumes the clip if nothing else holds it.
    func endHold() { release(.finger) }

    /// Pauses the clip on `view` (the page's audible surface) while a sheet
    /// covers it, and resumes it after, but only if it was running when
    /// covered: a clip the viewer had paused stays paused. See
    /// `SnapFeedCell.setCoveredBySheet`.
    func setCovered(_ covered: Bool, on view: VideoRenderView) {
        if covered { hold(.sheet, on: view) } else { release(.sheet) }
    }

    /// The sheet left while the page was no longer the playing one: its reason
    /// goes, and no play with it.
    func forgetSheetPause() {
        holds.remove(.sheet)
        owesPlay = false
    }

    /// What the finger did to the clip, for the leg no unit test can reach: a
    /// suite has no decoder, so "the player was told to stop" is all it can
    /// assert. `-media-log` says whether a player ANSWERED — the silent no-op
    /// this gesture spent a release doing is `answered=N`, and it looks
    /// identical from every other angle.
    private func traceViewerPlayback(_ action: String, paused: Bool) {
        #if DEBUG
        guard LaunchArgument.mediaLog.isPassed() else { return }
        // A player that took the instruction now reads the OPPOSITE of the
        // state it was moved out of; one that never heard it reads unchanged.
        let advancing = surface().map { pool?.isAdvancing(in: $0) ?? false } ?? false
        print(String(format: "[page-play] %.3f %@ paused=%@ answered=%@ page=%d",
                     CACurrentMediaTime(), action, paused ? "Y" : "N",
                     advancing == paused ? "N" : "Y", debugCurrentPage()))
        #endif
    }

    // MARK: - The playhead feed

    /// Keeps the page strip's clip bar fed — the cell calls it while the page
    /// is active on a clip (`SnapFeedCell.updatePlayheadFeed`).
    ///
    /// ⚠️ A DISPLAY LINK, and only while it is earning its place: the page is
    /// active, its collection's current page carries a clip, and the strip is
    /// therefore drawn as that clip's bar. A playhead has no notification to
    /// hang off — it advances because time passes — so something has to ask,
    /// and asking on the screen's own beat is the cheapest honest answer.
    ///
    /// The pool answers for the WATCHED surface, so this works on a page that
    /// joined its clip from a grid tile, which is every post opened from a card.
    func startPlayheadFeed() {
        publishPlayhead()
        guard playheadLink == nil else { return }
        #if DEBUG
        traceFeed("start")
        #endif
        let link = CADisplayLink(target: self, selector: #selector(publishPlayhead))
        // Thirty is smooth for a bar this size and half the work of sixty; the
        // range lets the system drop it further when the display does.
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        playheadLink = link
    }

    /// ⚠️ `CADisplayLink` RETAINS ITS TARGET. A feed that stopped without
    /// invalidating would go on ticking inside a reuse pool for the life of
    /// the app, holding its target alive — so every exit from the feeding
    /// state comes through here.
    func stopPlayheadFeed() {
        #if DEBUG
        if playheadLink != nil { traceFeed("stop") }
        #endif
        playheadLink?.invalidate()
        playheadLink = nil
        onPlayhead?(nil, 0)
        waitingSince = nil
        reportLoading(false)
    }

    /// Whether the display link is running — for tests.
    var isFeedingPlayhead: Bool { playheadLink != nil }

    private var playheadLink: CADisplayLink?

    #if DEBUG
    private var lastPlayheadTrace: CFTimeInterval = 0
    #endif

    /// One beat of the feed. Internal, not private, so a test can tick it
    /// without waiting for the display.
    @objc func publishPlayhead() {
        // The page this feeds is gone (the link holds this object, not the
        // cell): nothing is left to draw into, so the beat stops.
        guard let view = surface() else {
            playheadLink?.invalidate()
            playheadLink = nil
            return
        }
        let head = pool?.playhead(in: view)
        #if DEBUG
        if LaunchArgument.mediaLog.isPassed() {
            // ⚠️ ONCE A SECOND, not thirty times: a trace that costs more than
            // the thing it watches changes what it is watching. The fraction
            // and the length together, because a nil here has two causes — no
            // player at all, and a length not known yet — and only the second
            // is normal.
            let now = CACurrentMediaTime()
            if now - lastPlayheadTrace > 1 {
                lastPlayheadTrace = now
                print(String(format: "[page-play] %.3f playhead=%@ seconds=%@ page=%d post=%@ surface=%@",
                             now,
                             head.map { String(format: "%.3f", $0.fraction) } ?? "nil",
                             head.map { String(format: "%.1f", $0.seconds) } ?? "nil",
                             debugCurrentPage(), debugPostID(),
                             String(UInt(bitPattern: ObjectIdentifier(view).hashValue), radix: 16)))
            }
        }
        #endif
        onPlayhead?(head?.fraction, head?.seconds ?? 0)
        // Loading (#1537): no length yet, or the player waiting for media.
        let now = CACurrentMediaTime()
        let waiting = head == nil || (pool?.isWaitingToPlay(in: view) ?? false)
        if waiting {
            if waitingSince == nil { waitingSince = now }
        } else {
            waitingSince = nil
        }
        reportLoading(Self.isLoading(waitingFor: waitingSince.map { now - $0 }, lengthKnown: head != nil))
    }

    private func reportLoading(_ loading: Bool) {
        guard loading != reportedLoading else { return }
        reportedLoading = loading
        onLoading?(loading)
    }

    /// Whether the feed reports the clip loading. Tests.
    var isReportingLoading: Bool { reportedLoading }

        // MARK: - The scrub preview

    /// Fetches the frame the scrub card is pointing at, at a rate a decoder can
    /// actually keep.
    ///
    /// ⚠️ ONE IN FLIGHT, PLUS THE LATEST ASKED FOR. A thumb asks sixty times a
    /// second and a frame takes longer than that to decode, so requests issued
    /// per event would queue behind each other and the card would show where
    /// the thumb WAS, further behind with every point of travel. One request at
    /// a time, and when it lands, the most recent position is fetched if it has
    /// moved — which converges on the thumb instead of trailing it.
    func updateScrubPreview(_ fraction: Double?) {
        guard let fraction else {
            wantedPreviewFraction = nil
            onScrubPreviewLoading?(false)
            return
        }
        wantedPreviewFraction = fraction
        guard !isFetchingPreview else { return }
        fetchScrubPreview()
    }

    private func fetchScrubPreview() {
        guard let fraction = wantedPreviewFraction, let pool, let view = surface() else { return }
        isFetchingPreview = true
        onScrubPreviewLoading?(true)
        Task { [weak self] in
            let image = await pool.previewFrame(
                atFraction: fraction, in: view,
                maximumWidth: SnapScrubPreviewView.maxFrameWidth
            )
            guard let self else { return }
            isFetchingPreview = false
            // The gesture may have ended while this was decoding; the card is
            // already gone and its picture must not come back.
            guard let wanted = wantedPreviewFraction else { return }
            // ⚠️ A FAILED DECODE CHANGES NOTHING ON SCREEN. The card keeps the
            // last frame it had — the thumb has moved a little, not somewhere
            // else — and only says it is waiting while there is genuinely
            // nothing to show.
            if let image { onScrubPreviewPicture?(image) }
            if abs(wanted - fraction) > 0.001 {
                fetchScrubPreview()
            } else {
                onScrubPreviewLoading?(false)
            }
        }
    }

    private var wantedPreviewFraction: Double?
    private var isFetchingPreview = false

    // MARK: - Scrubbing the playhead

    /// How far from the asked-for moment a scrub's seek may land. Zero: frame
    /// accurate — see `seek(toFraction:)` for why a tolerant seek is what
    /// made the picture jump. `-scrub-tolerance <seconds>` overrides it in a
    /// debug build, for the A/B.
    static let scrubSeekTolerance: Double = {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let seconds = LaunchArgument.scrubTolerance.doubleValue(in: arguments) {
            return seconds
        }
        #endif
        return 0
    }()

    /// The bar asked for a moment of the clip: a tap on it, or a drag's
    /// release (`endScrub(at:)`).
    func seek(toFraction fraction: Double) {
        guard let pool, let view = surface() else { return }
        // ⚠️ EXACT. A tolerant seek let the player answer with whichever
        // frame it had nearest, usually a keyframe: the picture landed
        // somewhere near the moment, not on it.
        pool.seek(toFraction: fraction, in: view,
                  toleranceSeconds: Self.scrubSeekTolerance)
        #if DEBUG
        debugSeekRequests.append(fraction)
        #endif
        // The bar draws the finger itself (see
        // `SnapMediaPageBarView.heldPlayhead`); the fed playhead takes over
        // once the player has caught up.
    }

    /// A recycled page owes nothing to the post it showed: no resume to its
    /// hold or its sheet, and no preview it was waiting for.
    ///
    /// ⚠️ ALL OF THEM (#857). Before, only the drag's resume was cleared, so
    /// a cell recycled mid-hold kept its hold, and the next post's hold
    /// ending in `.failed` or `.cancelled` resumed a clip the viewer had
    /// paused. (A drag owes no resume any more: it never pauses, #2150.)
    func reset() {
        holds = []
        owesPlay = false
        wantedPreviewFraction = nil
        isFetchingPreview = false
    }

    #if DEBUG
    /// Tests only: every moment this page asked its player to go to.
    private(set) var debugSeekRequests: [Double] = []
    #endif

    /// A drag took the bar's thumb (#2150, the owner 2026-11-05): the clip
    /// is left as it is, playing (picture and sound) or paused, while the
    /// thumb moves. Only the card shows the target (`updateScrubPreview`).
    func beginScrub() {
        #if DEBUG
        guard let pool, let view = surface() else { return }
        if LaunchArgument.scrubLog.isPassed() {
            print(String(format: "[scrub] %.3f began paused=%@", CACurrentMediaTime(),
                         pool.isPaused(in: view) == true ? "Y" : "N"))
        }
        #endif
    }

    /// The release: the clip goes exactly where the thumb let go and keeps
    /// the state it had. A playing clip holds still under the seek and runs
    /// again only once it has landed (see `VideoPlaybackController
    /// .whenSeeksSettle`: resumed under a seek still in flight, the old
    /// picture played a few frames first). A cancel (nil) changes nothing:
    /// nothing was seeked.
    func endScrub(at fraction: Double?) {
        guard let fraction, let pool, let view = surface() else { return }
        let resumes = pool.isPaused(in: view) == false
        if resumes { pool.setPaused(true, in: view) }
        pool.seek(toFraction: fraction, in: view, toleranceSeconds: 0)
        #if DEBUG
        debugSeekRequests.append(fraction)
        let start = CACurrentMediaTime()
        #endif
        pool.whenSeeksSettle(in: view) { [weak self] in
            guard let self else { return }
            #if DEBUG
            if LaunchArgument.scrubLog.isPassed() {
                print(String(format: "[scrub] %.3f landed in %.0f ms head=%@", CACurrentMediaTime(),
                             (CACurrentMediaTime() - start) * 1000,
                             pool.playhead(in: view).map { String(format: "%.4f", $0.fraction) } ?? "nil"))
            }
            #endif
            // A page that stopped being watched meanwhile stays stopped.
            guard resumes, self.isActive(), self.surface() === view else { return }
            _ = self.startByItself(in: view)
        }
    }
}
