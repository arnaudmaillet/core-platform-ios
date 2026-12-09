import CoreModels
import CoreVideo
import FeedInterface
import Foundation

/// The heard face (#2769, the owner 2026-12-06): of the map's top three,
/// the first — the largest, the one wearing the halo — plays live with its
/// sound when it has one: a clip's picture and sound, or a photograph's
/// track under its picture. At most one; the other two keep their sheets.
///
/// - **Which**: the first of the three, by rank, if the feed says its post
///   is heard (`FeedFeatureBuilding.heardSound`): never a text post (#1999),
///   never a voice post (a voice heard unasked is intrusive). Otherwise none
///   — the sound never comes from another face than the halo's (the owner,
///   2026-12-07: the halo marks the largest post of any kind, the sound
///   follows it).
/// - **When**: after the pick, at rest, and on while the map moves — the
///   three keep their places through a gesture. A new pick on another face
///   hands the sound over (the old one fades out first). It stops — sound
///   out, player back to the pool — when its face leaves the three, when the
///   map is covered or left, the app leaves, or a voice takes the floor.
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
    /// uncovered, the app active, no voice holding the floor).
    func update(tops: [Top], mayPlay: Bool) {
        guard mayPlay, let heard = Self.pick(tops, sound: sound) else { return stop() }
        if let current, current.top.postID == heard.postID {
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
        guard let playback = start(heard.postID) else {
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

    /// Whether `postID`'s face plays live now (#2805): heard, a frame drawn.
    func drawsLive(_ postID: PostID?) -> Bool { isHeard(postID) && hasFrame }

    /// Stops the face that plays: its sound fades out, its player goes back
    /// to the pool.
    func stop() { stop(notifying: true) }

    private func stop(notifying: Bool) {
        guard let current else { return }
        self.current = nil
        current.playback.end(opened: false)
        if notifying { onFaceChange?(nil, nil) }
    }

    /// The face of `postID` opens: its playback, handed to the page — which
    /// joins its player, picture and sound carrying on — and ended as opened.
    /// Nil when that post is not the one heard.
    func takeForOpen(_ postID: PostID?) -> (any FeedHeardPlayback)? {
        guard let current, current.top.postID == postID else { return nil }
        self.current = nil
        onFaceChange?(nil, nil)
        current.playback.end(opened: true)
        return current.playback
    }

    // MARK: - What stops it from outside

    /// A voice holds the floor (#2207: a voice post or message plays, a take
    /// records): the heard face stops meanwhile.
    private(set) var voiceHoldsFloor = false
    private var floorObservers: [NSObjectProtocol] = []
    private var watch: Timer?

    /// Follows the voice's floor on `center`, telling `changed` each time.
    func followVoiceFloor(on center: NotificationCenter = .default, changed: @escaping @MainActor () -> Void) {
        guard floorObservers.isEmpty else { return }
        for (name, holds) in [(AudioFocus.voiceDidTake, true), (AudioFocus.voiceDidRelease, false)] {
            floorObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.voiceHoldsFloor = holds
                    changed()
                }
            })
        }
    }

    /// While a face plays, `check` runs every `interval` seconds: a sheet
    /// laid over the map tells nobody, and the check sees it.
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

    /// Whether `postID` is the post heard now.
    func isHeard(_ postID: PostID?) -> Bool { postID != nil && current?.top.postID == postID }

    /// The heard face's id, if one plays.
    var faceID: String? { current?.top.faceID }
}
