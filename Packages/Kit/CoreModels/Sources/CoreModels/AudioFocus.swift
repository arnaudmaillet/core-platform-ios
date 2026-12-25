import Foundation

/// The one owner of the sound (#3173): in the whole app one thing is heard at
/// a time, and the last one a PERSON started wins.
///
/// - **Who speaks takes the floor** (`take`): a voice being listened to, a
///   take being recorded, filming to a sound. Whoever held it yields.
/// - **The media yield**: the clips, the songs, the sound sheet's track, the
///   map's heard face. They `follow` the floor and are told what to do (`Cue`):
///   hold on their last frame, resume, or stay where they are.
/// - **What starts by itself asks first** (`holdsMedia`): a clip arriving on
///   screen never cuts what a person started, it waits.
/// - **A media a person plays by hand takes the floor back** (`takeForMedia`):
///   the voice pauses and keeps its place. Never from a take: all else is
///   silent until it is over.
/// - **One media played by hand at a time**: a track that keeps the sound from
///   its first play (the sound sheet's) says how to give it back
///   (`takeForMedia(by:yield:)`), and the next media a person plays takes it.
/// - **It knows who holds it**, so the release of one that no longer does
///   changes nothing: a voice cut by a take lets go after the take began, and
///   used to give the sound back under the microphone.
///
/// The muted previews (grids, bubbles), the interface's own sounds and the
/// haptics are outside of it.
///
/// ⚠️ PROCESS-WIDE ON PURPOSE (`shared`): the phone has one speaker. It holds
/// nothing of the viewer. Tests make their own.
///
/// It lives here because the voice engine (VoiceKit) and the players
/// (MediaPlayback) both need it and neither imports the other (#2373).
@MainActor
public final class AudioFocus {
    public static let shared = AudioFocus()

    /// What asks for the floor.
    public enum Source: Equatable, Sendable {
        /// A voice message, a voice post, a take listened back to.
        case voice
        /// A take, or filming to a sound: the microphone is open.
        case recording
        /// A clip, a song, a sound's track a person played by hand.
        case media
    }

    /// What the media that follow the floor are told.
    public enum Cue: Equatable, Sendable {
        /// Hold where you are, on the last frame, with no paused mark. `atOnce`:
        /// with no fade, a microphone is about to open — it still waits for the
        /// pause to land (`goesQuiet`).
        case yield(atOnce: Bool)
        /// The floor is free: what yielded goes on from where it was.
        case resume
        /// The floor is free, and nothing starts by itself: a call, Siri, the
        /// headphones coming out ended what held it.
        case stay
    }

    /// How long after a voice went quiet the media come back, so that a tap on
    /// the next voice does not bring the video back for an instant.
    public static let resumeWait: TimeInterval = 0.5

    /// Whether the media hold: from the moment somebody takes the floor to
    /// `resumeWait` after the last one went quiet. A holder gone without letting
    /// go holds nothing any more.
    public var holdsMedia: Bool { isHolding && (holder == nil || isTaken) }
    private var isHolding = false
    /// Whether the last hold ended by an interruption (`Cue.stay`).
    public private(set) var endedByInterruption = false
    /// Whether somebody holds the floor now.
    public var isTaken: Bool { holder?.owner != nil }
    /// Whether a microphone holds it.
    public var isRecording: Bool { isTaken && holder?.source == .recording && holder?.isLeaving == false }

    private struct Holder {
        weak var owner: AnyObject?
        let source: Source
        /// Over, its session on its way back.
        var isLeaving = false
        let yield: @MainActor (Source) -> Void
    }

    private struct Follower {
        weak var owner: AnyObject?
        let isFirst: Bool
        let told: @MainActor (Cue) -> Void
    }

    private struct KeptByMedia {
        weak var owner: AnyObject?
        let yield: @MainActor () -> Void
    }

    private var holder: Holder?
    private var keptByMedia: KeptByMedia?
    private var followers: [Follower] = []
    /// Counts the takes and the ends: a wait answers for its own release only.
    private var turn = 0
    /// How long the media said they take to go quiet, at the last `yield`.
    private var quietDelay: TimeInterval = 0
    private let now: @MainActor () -> TimeInterval
    private let after: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void

    /// Tests pass their own clock (`now`, `after`).
    public init(
        now: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        after: @escaping @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, body in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { body() } }
        }
    ) {
        self.now = now
        self.after = after
    }

    // MARK: - Who speaks

    /// `owner` takes the floor, because a person started it: whoever held it
    /// yields (`yield`, told what took it), and the media hold.
    ///
    /// Returns how long to wait before touching the audio session — the time
    /// the media take to fade out: a category changed under a playing clip cuts
    /// its sound (#2185). Nil when the floor is refused: a take is under way,
    /// and nothing is heard until it is over.
    @discardableResult
    public func take(
        _ source: Source, by owner: AnyObject, yield: @escaping @MainActor (Source) -> Void
    ) -> TimeInterval? {
        let isAgain = holder?.owner === owner
        if isRecording, source == .voice, !isAgain { return nil }
        let previous = isAgain ? nil : holder
        turn += 1
        holder = Holder(owner: owner, source: source, yield: yield)
        previous?.yield(source)
        quietDelay = 0
        guard !isHolding else { return 0 }
        isHolding = true
        tell(.yield(atOnce: source == .recording))
        return quietDelay
    }

    /// `owner` is over, and lets the floor go (`release`) once its session is
    /// given back: the media still hold, but a take refuses nothing any more —
    /// its draft may be listened to at once.
    public func leaves(_ owner: AnyObject) {
        if isHeld(by: owner) { holder?.isLeaving = true }
    }

    /// `owner` lets the floor go. `quietSince`: when it stopped being heard, on
    /// `systemUptime` — a voice paused by hand keeps the floor a moment, and the
    /// session takes another to be given back; the wait is counted from there.
    /// `interrupted`: the system ended it, and nothing resumes by itself.
    public func release(by owner: AnyObject, quietSince: TimeInterval? = nil, interrupted: Bool = false) {
        guard holder?.owner === owner else { return }
        holder = nil
        turn += 1
        guard !interrupted else { return end(.stay) }
        let mine = turn
        let wait = Self.resumeWait - (now() - (quietSince ?? now()))
        guard wait > 0 else { return end(.resume) }
        after(wait) { [weak self] in
            guard let self, turn == mine else { return }
            end(.resume)
        }
    }

    /// Whether `owner` holds the floor.
    public func isHeld(by owner: AnyObject) -> Bool { holder?.owner === owner }

    // MARK: - The media

    /// A person plays a media by hand: the voice pauses, keeping its place, and
    /// the media that held resume now. False, and nothing moves, during a take.
    ///
    /// `owner` keeps the sound from then on, paused or not, until another media
    /// is played by hand (`yield`) or it `leavesMedia`. With no owner, the media
    /// only takes it from whoever kept it.
    @discardableResult
    public func takeForMedia(by owner: AnyObject? = nil, yield: @escaping @MainActor () -> Void = {}) -> Bool {
        guard !isRecording else { return false }
        let previous = holder, kept = keptByMedia
        holder = nil
        turn += 1
        keptByMedia = owner.map { KeptByMedia(owner: $0, yield: yield) }
        previous?.yield(.media)
        if let last = kept?.owner, last !== owner { kept?.yield() }
        end(.resume)
        return true
    }

    /// `owner` gives the sound back by itself: its screen went.
    public func leavesMedia(_ owner: AnyObject) {
        if keptByMedia?.owner === owner { keptByMedia = nil }
    }

    /// `owner` follows the floor until it goes. Followers are told in the order
    /// they came, those who asked to be `first` before the others: what puts the
    /// audio session back has to, before anything plays in it again.
    public func follow(_ owner: AnyObject, first: Bool = false, _ told: @escaping @MainActor (Cue) -> Void) {
        unfollow(owner)
        let place = first ? followers.firstIndex { !$0.isFirst } ?? followers.endIndex : followers.endIndex
        followers.insert(Follower(owner: owner, isFirst: first, told: told), at: place)
    }

    public func unfollow(_ owner: AnyObject) {
        followers.removeAll { $0.owner == nil || $0.owner === owner }
    }

    /// A media answering `yield` says how long it takes to go quiet.
    public func goesQuiet(in delay: TimeInterval) {
        quietDelay = max(quietDelay, delay)
    }

    private func end(_ cue: Cue) {
        guard isHolding else { return }
        isHolding = false
        endedByInterruption = cue == .stay
        tell(cue)
    }

    private func tell(_ cue: Cue) {
        for follower in followers where follower.owner != nil { follower.told(cue) }
    }
}
