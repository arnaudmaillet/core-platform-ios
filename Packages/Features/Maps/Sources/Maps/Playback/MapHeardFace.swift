import CoreModels
import CoreVideo
import FeedInterface
import Foundation
import UIKit

/// The heard face (#2769, the owner 2026-12-06): of the map's top three,
/// the first — the largest, the one wearing the halo — plays live with its
/// sound when it has one: a clip's picture and sound, or a photograph's
/// track under its picture. At most one; the other two keep their sheets.
///
/// - **Which**: the first of the three, by rank, if the feed says its post
///   is heard (`FeedFeatureBuilding.heardSound`): never a text post (#1999)
///   but a voice post, by its voice (#2952: its tile plays it, muted at
///   launch like the rest, #2929). Otherwise none
///   — the sound never comes from another face than the halo's (the owner,
///   2026-12-07: the halo marks the largest post of any kind, the sound
///   follows it).
/// - **When**: after the pick, at rest, and on while the map moves — the
///   three keep their places through a gesture. A new pick on another face
///   hands the sound over (the old one fades out first). It stops — sound
///   out, player back to the pool — when its face leaves the three, when the
///   map is left or the app leaves. Under a cover that will go — a sheet,
///   Notification Centre, a voice holding the floor — it holds on its last
///   frame and plays on when the cover ends (#2839).
/// - **One stack**: the playback is the feed's (`FeedHeardPlayback`): the
///   posts' pool, decoder, byte cache and sound rules. No player here, no
///   video view over the map.
///
/// "At most one face holds a player: the one heard" — the rule that replaced
/// `GeoDiscoveryRepository.previewVideoURL`'s.
@MainActor
final class MapHeardFace {
    /// One of the three: its face and its post, by rank.
    struct Top: Equatable {
        let faceID: String
        let postID: PostID
    }

    /// The face heard among `tops` (by rank): the first, if it has a sound.
    /// Pure.
    static func pick(_ tops: [Top], sound: (PostID) -> FeedHeardSound?) -> Top? {
        guard let first = tops.first, sound(first.postID) != nil else { return nil }
        return first
    }

    private let sound: (PostID) -> FeedHeardSound?
    private let start: (PostID) -> (any FeedHeardPlayback)?
    private(set) var current: (top: Top, playback: any FeedHeardPlayback)?
    /// The face heard (its live picture), or nil: the scene's to draw.
    var onFaceChange: ((_ faceID: String?, _ sound: FeedHeardSound?) -> Void)?
    /// A decoded frame of the heard clip, for its face.
    var onFrame: ((_ faceID: String, _ frame: CVPixelBuffer) -> Void)?

    init(
        sound: @escaping (PostID) -> FeedHeardSound?,
        start: @escaping (PostID) -> (any FeedHeardPlayback)?
    ) {
        self.sound = sound
        self.start = start
    }

    /// The three now, by rank, and whether the map may play (on screen,
    /// uncovered, the app active, no voice holding the floor). `covered`:
    /// it may not only for a cover over the map that will go — a sheet,
    /// Notification Centre, a voice (#2839) — and the face heard holds on
    /// its frame meanwhile, to play on from there.
    func update(tops: [Top], mayPlay: Bool, covered: Bool = false) {
        guard let heard = Self.pick(tops, sound: sound) else { return stop() }
        if stoppedOn != heard.postID { stoppedOn = nil }
        guard mayPlay else {
            guard covered, let current, current.top.postID == heard.postID else { return stop() }
            return hold(current.playback)
        }
        if let current, current.top.postID == heard.postID {
            if isHeld, stoppedOn == nil {
                isHeld = false
                current.playback.playOn()
            }
            // The same post, maybe under another face id (a re-keyed group):
            // it plays on.
            guard current.top.faceID != heard.faceID else { return }
            self.current = (heard, current.playback)
            bind(current.playback, to: heard.faceID)
            onFaceChange?(heard.faceID, current.playback.sound)
            return
        }
        // Straight from one face to the next, no "none" between: the faces
        // carry the halo across (`MapHaloHandoff`).
        stop(notifying: false)
        // A close that flew home live (#2926): the face adopts the player it
        // landed on — playing and heard, nothing restarts.
        guard let playback = landedPlayback(for: heard.postID) ?? start(heard.postID) else {
            onFaceChange?(nil, nil)
            return
        }
        current = (heard, playback)
        hasFrame = false
        bind(playback, to: heard.faceID)
        onFaceChange?(heard.faceID, playback.sound)
    }

    private func bind(_ playback: any FeedHeardPlayback, to faceID: String) {
        playback.onFrame = { [weak self] frame in
            self?.hasFrame = true
            self?.onFrame?(faceID, frame)
        }
    }

    /// Whether the face heard has drawn a frame of its clip yet.
    private(set) var hasFrame = false

    /// Whether the face heard is held under a cover (#2839): paused on its
    /// last frame — never black, the halo on — its player kept.
    private(set) var isHeld = false

    /// Whether a face plays now: heard, not held.
    var isPlaying: Bool { current != nil && !isHeld }

    private func hold(_ playback: any FeedHeardPlayback) {
        guard !isHeld else { return }
        isHeld = true
        playback.hold()
    }

    /// Whether `postID`'s face plays live now (#2805): heard, a frame drawn.
    func drawsLive(_ postID: PostID?) -> Bool { isHeard(postID) && hasFrame }

    /// Stops the face that plays: its sound fades out, its player goes back
    /// to the pool.
    func stop() { stop(notifying: true) }

    private func stop(notifying: Bool) {
        guard let current else { return }
        self.current = nil
        stoppedOn = nil
        isHeld = false
        current.playback.end(opened: false)
        if notifying { onFaceChange?(nil, nil) }
    }

    /// The face of `postID` opens: its playback, handed to the page — which
    /// joins its player, picture and sound carrying on — and ended as opened.
    /// Nil when that post is not the one heard.
    ///
    /// The player is KEPT for the face (#2926, the map's reader), the reader
    /// closing home to it (`kept`), rather than let go once the page leaves
    /// it — when the playback can be kept.
    func takeForOpen(_ postID: PostID?) -> (any FeedHeardPlayback)? {
        guard let current, current.top.postID == postID else { return nil }
        self.current = nil
        stoppedOn = nil
        if isHeld {
            isHeld = false
            current.playback.playOn()
        }
        onFaceChange?(nil, nil)
        releaseKept()
        if let heardReturn = current.playback.keepForReturn() {
            kept = (current.top, heardReturn)
        } else {
            current.playback.end(opened: true)
        }
        return current.playback
    }

    // MARK: - The face kept for its reader's close (#2926)

    /// The opened face's player, kept while its post is read.
    private(set) var kept: (top: Top, heardReturn: any FeedHeardReturn)?

    /// The reader shows `postID`: away from the opened post the kept player
    /// parks, back on it the page joins it again.
    func readerShows(_ postID: PostID) {
        guard let kept else { return }
        kept.heardReturn.readerShowsOpenedPost(kept.top.postID == postID)
    }

    /// A close stages toward the kept face: its live picture for the card.
    func beginArrival() -> UIView? { kept?.heardReturn.beginArrival() }

    /// The close's picture has crossed `share` to the face.
    func crossArrival(_ share: CGFloat) { kept?.heardReturn.crossArrival(share) }

    /// The close was abandoned.
    func abandonArrival() { kept?.heardReturn.abandonArrival() }

    /// The face that flew home live, taken by the pick that names it.
    private func landedPlayback(for postID: PostID) -> (any FeedHeardPlayback)? {
        guard let kept, kept.top.postID == postID, let landed = kept.heardReturn.land() else { return nil }
        self.kept = nil
        return landed
    }

    /// No close is coming home to the kept face any more.
    func releaseKept() {
        kept?.heardReturn.release()
        kept = nil
    }

    // MARK: - What stops it from outside

    /// A voice holds the floor (#2207: a voice post or message plays, a take
    /// records), or let it go a moment ago: the heard face holds meanwhile.
    var voiceHoldsFloor: Bool { focus?.holdsMedia ?? false }
    /// The post held when a call, Siri or the headphones ended the voice: it
    /// stays held, nothing starts by itself (#3173), until another is picked —
    /// the viewer moved the map — or the map is left.
    private var stoppedOn: PostID?
    /// The app's one owner of the sound (#3173).
    private var focus: AudioFocus?
    private var watch: Timer?

    /// Follows the floor of `focus`, telling `changed` each time it moves.
    func followVoiceFloor(of focus: AudioFocus = .shared, changed: @escaping @MainActor () -> Void) {
        self.focus = focus
        focus.follow(self) { [weak self] cue in
            if cue == .stay, let self, isHeld { stoppedOn = current?.top.postID }
            changed()
        }
    }

    /// The covers over the map, followed (#2839): `changed` as one comes or
    /// goes, so a face held under it plays on the moment it ends.
    private var coverWatch: MapHeardCoverWatch?

    /// Follows the covers of `window` on `center`, once.
    func followCovers(
        on center: NotificationCenter = .default,
        activity: AppActivity = .shared,
        window: @escaping @MainActor () -> UIWindow?,
        changed: @escaping @MainActor () -> Void
    ) {
        guard coverWatch == nil else { return }
        coverWatch = MapHeardCoverWatch(center: center, activity: activity, window: window, changed: changed)
    }

    /// While a face plays or holds, `check` runs every `interval` seconds: a
    /// backstop to the covers' own signals (`MapHeardCoverWatch`, #2839).
    func watchWhilePlaying(every interval: TimeInterval = 0.5, _ check: @escaping @MainActor () -> Void) {
        guard current != nil else {
            watch?.invalidate()
            watch = nil
            return
        }
        guard watch == nil else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { _ in MainActor.assumeIsolated { check() } }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    /// The viewer muted or unmuted the map (#2929): the face heard keeps its
    /// picture, its sound fades out or back in (`FeedHeardPlayback`).
    func soundChoiceChanged() {
        current?.playback.soundChoiceChanged()
    }

    /// Whether `postID` is the post heard now.
    func isHeard(_ postID: PostID?) -> Bool { postID != nil && current?.top.postID == postID }

    /// The heard face's id, if one plays.
    var faceID: String? { current?.top.faceID }
}
