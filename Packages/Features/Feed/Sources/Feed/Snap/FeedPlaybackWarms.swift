import CoreModels
import DesignSystem
import FeedInterface
import Foundation
import LaunchArguments
import MediaPlayback
import PostSurfaces
import VoiceKitUI

/// The playback warms: a map marker's clip started before the flight, and the
/// posts a surface is about to open, with their first comments. Built once by
/// `FeedFeatureBuilder`.
@MainActor
struct FeedPlaybackWarms {
    private let repository: any FeedProviding
    private let videoPlayback: VideoPlaybackController?
    /// The builder's one warm of a post's first comments (#2002).
    private let postOpenWarm: PostOpenWarm?
    /// The builder's one warm of text pages' openings (#2855).
    private let textOpeningWarm: PostOpenWarm?
    /// The tracks a photograph or a carousel is set to (#1849).
    private let soundProvider: (any PostSoundProviding)?
    /// The map's heard clips' one fade (#2769): the pool's audible volume is
    /// one number.
    private let heardFade = HeardSoundFade()

    init(
        dependencies: FeedFeatureBuilder.Dependencies, postOpenWarm: PostOpenWarm?, textOpeningWarm: PostOpenWarm?
    ) {
        repository = dependencies.repository
        videoPlayback = dependencies.videoPlayback
        soundProvider = dependencies.soundProvider
        self.postOpenWarm = postOpenWarm
        self.textOpeningWarm = textOpeningWarm
    }

    /// What `postID` is heard by on the map (#2769), when the post is held.
    func heard(_ postID: PostID) -> MapHeard? {
        guard let entry = repository.peekPost(postID) else { return nil }
        return MapHeard.of(
            entry, track: soundProvider?.sound(forPost: postID)?.previewURL,
            autoplays: MediaPlaybackPolicy.autoplays, lowPowerMode: LowPowerMode.savesBattery,
            voices: VoicePostDisplay.areDrawn
        )
    }

    /// The map's heard face's playback (#2769), started; nil without a pool
    /// or a sound.
    func startHeardPlayback(of postID: PostID) -> (any FeedHeardPlayback)? {
        guard let videoPlayback, let heard = heard(postID) else { return nil }
        let rules = HeardSoundRules(session: videoPlayback.feedSound)
        switch heard {
        case .clip(let url, let scope):
            let playback = HeardClipPlayback(pool: videoPlayback, url: url, scope: scope, rules: rules, fader: heardFade)
            playback.start()
            return playback
        case .track(let url):
            let playback = HeardTrackPlayback(pool: videoPlayback, url: url, rules: rules)
            playback.start()
            return playback
        }
    }

    /// Starts `postID`'s page player now, at `seconds` into its clip — a finger
    /// has landed on its map marker (#646). Nil when the post is not hydrated
    /// yet (the map warms visible posts' DATA on every settle, so it usually
    /// is), when it is not a single clip, when autoplay is off, or without a
    /// player pool. The caller ends it: see `FlightPlaybackWarm.end(opened:)`.
    /// `page`: a collection's page (a shared gallery's tile, #2820); the
    /// head by default.
    @MainActor
    public func warmPlayback(
        of postID: PostID, at seconds: TimeInterval?, page: Int = 0
    ) -> (any FeedPlaybackWarm)? {
        let entry = repository.peekPost(postID)
        // Not gated on autoplay (#702): the flight lands on a full-screen post,
        // which plays whatever Autoplay says.
        guard let videoPlayback, let entry,
              let clip = FlightPlaybackWarm.warmableClip(of: entry, page: page) else {
            #if DEBUG
            if LaunchArgument.zoomLiveLog.isPassed() {
                print("[zoom-live] warm refused \(postID.rawValue): pool=\(videoPlayback != nil) "
                      + "autoplay=\(MediaPlaybackPolicy.autoplays) hydrated=\(entry != nil) "
                      + "attachments=\(entry?.post.attachments.map { $0.mimeType } ?? [])")
            }
            #endif
            return nil
        }
        let warm = FlightPlaybackWarm(pool: videoPlayback, url: clip.url, scope: clip.scope)
        warm.start(at: seconds)
        return warm
    }

    public func prewarmPosts(_ ids: [PostID]) async {
        #if DEBUG
        // See `isColdOpenForced`: a warmed corpus seeds synchronously and the
        // cold path is unreachable, which is why it could only be filmed by
        // accident on a slow machine.
        guard !Self.isColdOpenForced else { return }
        #endif
        // The map's visible pins and the sound sheet's posts warm their first
        // comments too, queued behind what is on screen elsewhere (#2002).
        postOpenWarm?.warmLater(ids)
        await repository.prewarm(ids)
    }

    /// The map's text markers' openings (#2855): queued, one post at a time,
    /// behind what is already asked — each screenful fans out to its
    /// threads' replies.
    func prewarmTextOpenings(_ ids: [PostID]) {
        #if DEBUG
        guard !Self.isColdOpenForced else { return }
        #endif
        textOpeningWarm?.warmLater(ids)
    }

    #if DEBUG
    /// `-feed-cold-open [ms]`: forces the path a FIRST open takes, and holds it
    /// open long enough to film.
    ///
    /// ⚠️ THE COLD PATH IS NORMALLY UNREACHABLE ON DEMAND, and that is the
    /// point of this. `prewarmVisiblePosts` warms up to 16 posts on every
    /// viewport settle, seconds before any tap, and the seed below is
    /// all-or-nothing — so whether a given pin opens cold depends on a Set's
    /// iteration order and on which sweep was cancelled by the next. A defect
    /// reachable only by luck is a defect nobody can prove fixed.
    ///
    /// It suppresses the prewarm, forbids the synchronous seed, and delays the
    /// hydration by `ms` (default 800). The delay sits on the POST fetch alone,
    /// not the transport, so the map's own markers stay fast and the window
    /// under test is the only slow thing.
    static var isColdOpenForced: Bool {
        LaunchArgument.feedColdOpen.isPassed()
    }
    #endif
}
