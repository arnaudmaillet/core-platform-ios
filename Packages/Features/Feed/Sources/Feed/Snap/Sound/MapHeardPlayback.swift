import AVFoundation
import CoreModels
import CoreVideo
import FeedInterface
import MediaCore
import MediaPlayback
import UIKit

/// The map's heard face (#2769), the feed's side: which posts have a sound
/// the map may play, and the playback that plays it — the posts' own pool
/// and rules, nothing of its own.
enum MapHeard: Equatable {
    /// A single clip: its player, under the post's scope, as its page plays it.
    case clip(url: URL, scope: String)
    /// A photograph's or a carousel's track (#1849).
    case track(URL)

    var sound: FeedHeardSound {
        switch self {
        case .clip: .clip
        case .track: .track
        }
    }

    /// What `entry` is heard by on the map: a single clip by its clip, a
    /// photograph or a carousel by its track; a voice post — a text post
    /// whose caption speaks, while voice posts are drawn (`voices`, #2204) —
    /// by its voice (#2952, the owner 2026-12-15: its tile plays it as a
    /// media plays its sound, muted at launch like the rest, #2929); a text
    /// post (#1999), or a media whose caption speaks, by nothing — nor
    /// anything with Autoplay off or under Low Power Mode, where the map
    /// keeps its sheets. Pure.
    static func of(
        _ entry: FeedEntry, track: URL?, autoplays: Bool, lowPowerMode: Bool, voices: Bool = false
    ) -> MapHeard? {
        guard autoplays, !lowPowerMode else { return nil }
        if let voice = entry.post.voice {
            guard voices, entry.post.attachments.isEmpty, let url = voice.url else { return nil }
            return .track(url)
        }
        guard let head = entry.post.attachments.first else { return nil }
        if entry.post.attachments.count == 1, MediaKind(mimeType: head.mimeType) == .video, let url = head.url {
            return .clip(url: url, scope: entry.post.id.rawValue)
        }
        return track.map(MapHeard.track)
    }
}

/// The sound's level, faded on one clock (#2769): the pool's audible volume
/// is one number, so two fades never run at once — a new one finishes the
/// one before it at once (its completion runs) and starts from where it was.
@MainActor
final class HeardSoundFade {
    private var link: CADisplayLink?
    private var from: Float = 0
    private var to: Float = 0
    private var start: CFTimeInterval = 0
    private var duration: TimeInterval = 0
    private var apply: (@MainActor (Float) -> Void)?
    private var completion: (@MainActor () -> Void)?
    /// The level now.
    private(set) var level: Float = 0

    /// Fades from `level` to `target` over `duration`, through `apply`.
    func fade(
        to target: Float, over duration: TimeInterval, apply: @escaping @MainActor (Float) -> Void,
        completion: (@MainActor () -> Void)? = nil
    ) {
        finish()
        from = level
        to = target
        self.duration = duration
        self.apply = apply
        self.completion = completion
        start = CACurrentMediaTime()
        guard duration > 0 else { return finish() }
        let link = CADisplayLink(target: HeardFadeTarget(self), selector: #selector(HeardFadeTarget.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func tick() {
        let progress = Float(min(1, (CACurrentMediaTime() - start) / duration))
        level = from + (to - from) * progress
        apply?(level)
        if progress >= 1 { finish() }
    }

    /// Lands the running fade where it was going, now.
    func finish() {
        link?.invalidate()
        link = nil
        guard let apply else { return }
        level = to
        apply(level)
        self.apply = nil
        let done = completion
        completion = nil
        done?()
    }
}

private final class HeardFadeTarget: NSObject {
    weak var fade: HeardSoundFade?
    init(_ fade: HeardSoundFade) { self.fade = fade }
    @MainActor @objc func tick() { fade?.tick() }
}

/// The rules the heard face is heard by (#2769), the feed's: the device
/// decides (`FeedSoundSession`, #1931), and on the map another app's audio
/// always wins — the face plays its picture and stays silent. So does the
/// viewer's mute (#2929, `FeedSoundSession.isMutedByChoice`).
@MainActor
struct HeardSoundRules {
    let session: FeedSoundSession
    var otherAudioPlaying: @MainActor () -> Bool = {
        let audio = AVAudioSession.sharedInstance()
        return audio.isOtherAudioPlaying || audio.secondaryAudioShouldBeSilencedHint
    }

    /// Whether the face may take the sound at all: no other app's audio,
    /// and the viewer has not muted the map.
    var mayTakeSound: Bool { !otherAudioPlaying() && !session.isMutedByChoice }
}

/// A single clip heard on the map (#2769): the page's own player, started
/// through a touch-down warm (`FlightPlaybackWarm`, #646) on its off-screen
/// surface, its frames handed to the faces (`VideoFrameConsumer`), its sound
/// made the pool's audible one once its first frame is decoded, faded in.
@MainActor
final class HeardClipPlayback: FeedHeardPlayback, VideoFrameConsumer {
    private let warm: FlightPlaybackWarm
    private let pool: VideoPlaybackController
    private let rules: HeardSoundRules
    private let fader: HeardSoundFade
    private let url: URL
    private let scope: String
    /// The page's carrier, back from the post (#2798), until this surface
    /// has its first frame.
    private var carrier: VideoRenderView?
    private var hasFrame = false
    private var hasEnded = false
    private var tookSound = false

    let sound = FeedHeardSound.clip
    var onFrame: ((CVPixelBuffer) -> Void)?

    /// How long the sound takes to come in, and to go.
    static let fadeIn: TimeInterval = 0.3
    static let fadeOut: TimeInterval = 0.2

    convenience init(
        pool: VideoPlaybackController, url: URL, scope: String, rules: HeardSoundRules, fader: HeardSoundFade
    ) {
        let warm = FlightPlaybackWarm(pool: pool, url: url, scope: scope)
        #if DEBUG
        warm.surface.debugLabel = "map-heard"
        #endif
        self.init(warm: warm, pool: pool, url: url, scope: scope, rules: rules, fader: fader)
    }

    private init(
        warm: FlightPlaybackWarm, pool: VideoPlaybackController, url: URL, scope: String,
        rules: HeardSoundRules, fader: HeardSoundFade
    ) {
        self.pool = pool
        self.rules = rules
        self.fader = fader
        self.url = url
        self.scope = scope
        self.warm = warm
        warm.surface.frameConsumer = self
    }

    /// The face adopts the player its close flew home live (#2926,
    /// `HeardClipReturn.land`): already playing, and heard now at full level
    /// — the flight brought its sound up — so nothing restarts and nothing
    /// fades in again. Its frames reach the face from its next one.
    static func adopting(
        _ warm: FlightPlaybackWarm, pool: VideoPlaybackController, url: URL, scope: String,
        rules: HeardSoundRules, fader: HeardSoundFade
    ) -> HeardClipPlayback {
        let playback = HeardClipPlayback(warm: warm, pool: pool, url: url, scope: scope, rules: rules, fader: fader)
        rules.session.setWatching(true, by: playback, readsRinger: true)
        guard rules.mayTakeSound else { return playback }
        playback.tookSound = true
        fader.fade(to: 1, over: 0) { pool.setAudibleVolume($0) }
        pool.setAudibleSurface(warm.surface)
        return playback
    }

    /// Plays from where its page left it, muted until its first frame — or,
    /// back from that page (#2798, `FeedClipHandoff`), heard on from the
    /// page's player at once.
    func start() {
        rules.session.setWatching(true, by: self, readsRinger: true)
        let handed = FeedClipHandoff.take(url: url)
        if handed == nil { FeedClipHandoff.forget() }
        warm.start(at: nil)
        if let handed { takeSoundBack(from: handed) }
    }

    /// The page's clip, handed back still playing: this surface joins the
    /// player and is heard at full level, carried through the beat before it
    /// binds (`carryAudible`) — no silence, no fade from 0. Another app's
    /// audio playing, the clip goes quiet as the page's leaving left it.
    private func takeSoundBack(from carrier: VideoRenderView) {
        self.carrier = carrier
        guard rules.mayTakeSound else {
            if pool.currentAudibleSurface === carrier { pool.setAudibleSurface(nil) }
            return
        }
        tookSound = true
        let pool = pool
        fader.fade(to: 1, over: 0) { pool.setAudibleVolume($0) }
        pool.carryAudible(from: carrier)
        pool.setAudibleSurface(warm.surface)
    }

    /// The carrier goes once this surface draws the player.
    private func releaseCarrier() {
        guard let carrier else { return }
        self.carrier = nil
        pool.detachSurface(carrier, reason: "clip handback taken")
    }

    func consume(_ buffer: CVPixelBuffer, at itemTime: CMTime) {
        guard !hasEnded else { return }
        if !hasFrame {
            hasFrame = true
            // A page's carrier, handed back heard, keeps its sound, and an
            // adopted playback is heard already (`adopting`); handed
            // back muted (#2929) and unmuted since, the frame takes it.
            if carrier != nil { releaseCarrier() }
            if !tookSound { takeSound() }
        }
        onFrame?(buffer)
    }

    /// The pool hears this surface, from silence, unless another app's audio
    /// plays: then the picture plays alone.
    private func takeSound() {
        guard rules.mayTakeSound else { return }
        tookSound = true
        pool.setAudibleVolume(0)
        fader.finish()
        pool.setAudibleSurface(warm.surface)
        fadeSound(to: 1, over: Self.fadeIn)
    }

    func fadeSound(to level: Float, over duration: TimeInterval) {
        guard tookSound else { return }
        let pool = pool
        fader.fade(to: level, over: duration) { pool.setAudibleVolume($0) }
    }

    func hold() {
        guard !hasEnded else { return }
        warm.pause()
        // The fade's level to silence: the take after starts from there.
        fader.fade(to: 0, over: 0) { _ in }
        tookSound = false
        // A page's carrier, still unbound, goes too: the first frame after
        // takes the sound as at a start.
        releaseCarrier()
        // The pool's level is one number: a held face is not heard, and
        // leaves it whole for whoever is.
        guard pool.currentAudibleSurface === warm.surface else { return }
        pool.setAudibleSurface(nil)
        pool.setAudibleVolume(1)
    }

    func playOn() {
        guard !hasEnded else { return }
        warm.resume(at: nil)
        // Before its first frame, that frame takes the sound (`consume`).
        if hasFrame { takeSound() }
    }

    /// The viewer's mute moved (#2929): muted, the sound fades out and the
    /// pool hears nothing, the picture plays on; unmuted, it fades in as at
    /// a start — once the clip has a frame (before, that frame takes it).
    func soundChoiceChanged() {
        guard !hasEnded else { return }
        if !rules.mayTakeSound {
            guard tookSound else { return }
            tookSound = false
            let pool = pool, surface = warm.surface
            fader.fade(to: 0, over: Self.fadeOut, apply: { pool.setAudibleVolume($0) }) {
                guard pool.currentAudibleSurface === surface else { return }
                pool.setAudibleSurface(nil)
                pool.setAudibleVolume(1)
            }
            return
        }
        guard !tookSound, hasFrame else { return }
        takeSound()
    }

    func makeLiveView() -> UIView? {
        let view = VideoRenderView()
        view.videoGravity = .resizeAspectFill
        view.isUserInteractionEnabled = false
        return warm.mirror(onto: view) ? view : nil
    }

    // MARK: FeedPlaybackWarm

    var hasPicture: Bool { warm.hasPicture }
    func mirror(onto surface: UIView) -> Bool { warm.mirror(onto: surface) }
    func resume(at seconds: TimeInterval?) { warm.resume(at: seconds) }
    func pause() { warm.pause() }
    func unmirror(from surface: UIView) { warm.unmirror(from: surface) }

    /// Opened: the page joins this player and hears it (its own audible
    /// surface is the same player), and the warm lets go once it is alone.
    /// The pool carries it heard until the page has joined (#2793,
    /// `carryAudible`): no beat of silence while the page names a surface
    /// still empty. Anything else: the sound fades out, then the player goes
    /// back to the pool.
    func end(opened: Bool) {
        guard !hasEnded else { return }
        guard !opened else {
            letGoAsOpened()
            return warm.end(opened: true)
        }
        hasEnded = true
        onFrame = nil
        warm.surface.frameConsumer = nil
        rules.session.setWatching(false, by: self)
        releaseCarrier()
        let pool = pool, surface = warm.surface, warm = warm
        let release: @MainActor @Sendable () -> Void = {
            if pool.currentAudibleSurface === surface {
                pool.setAudibleSurface(nil)
                pool.setAudibleVolume(1)
            }
            warm.end(opened: false)
        }
        guard tookSound else { return release() }
        let step = Self.fadeOutLevel(isHeard: { pool.currentAudibleSurface === surface }, set: pool.setAudibleVolume)
        fader.fade(to: 0, over: Self.fadeOut, apply: step, completion: release)
    }

    /// Opened: the page hears the player from here (`end(opened:)`), the warm
    /// still holding it.
    private func letGoAsOpened() {
        hasEnded = true
        onFrame = nil
        warm.surface.frameConsumer = nil
        rules.session.setWatching(false, by: self)
        releaseCarrier()
        FeedClipHandoff.didOpen(url)
        fader.finish()
        guard tookSound else { return }
        pool.setAudibleVolume(1)
        pool.carryAudible(from: warm.surface)
    }

    /// Opened and kept for its face (#2926): the page joins and hears it as
    /// at any open, and the warm is not let go — the face the reader closes
    /// home to plays it on (`HeardClipReturn`).
    func keepForReturn() -> (any FeedHeardReturn)? {
        guard !hasEnded else { return nil }
        letGoAsOpened()
        return HeardClipReturn(warm: warm, pool: pool, url: url, scope: scope, rules: rules, fader: fader)
    }

    /// The fade out's step: the pool's audible level is ONE number, whoever
    /// is heard. While this surface is heard, it falls with the fade; once
    /// another took the sound — another post opened from the map, its page
    /// heard at once (#2793, the owner 2026-12-08: that post stayed silent,
    /// the fade having carried ITS level to 0) — the level goes back to full
    /// once, and the fade touches it no more.
    static func fadeOutLevel(
        isHeard: @escaping @MainActor () -> Bool, set: @escaping @MainActor (Float) -> Void
    ) -> @MainActor (Float) -> Void {
        var handedOver = false
        return { level in
            guard !handedOver else { return }
            guard isHeard() else {
                handedOver = true
                return set(1)
            }
            set(level)
        }
    }

    #if DEBUG
    /// The surface holding the loan. Tests.
    var debugSurface: VideoRenderView { warm.surface }
    #endif
}

/// A photograph's or a carousel's track heard on the map (#2769): the song
/// player the feed's pages use (`FeedSongPlayer`), through the pool's byte
/// cache. The face keeps its picture.
@MainActor
final class HeardTrackPlayback: FeedHeardPlayback {
    private let song: FeedSongPlayer
    private let url: URL
    private let rules: HeardSoundRules
    private let fader = HeardSoundFade()
    private var hasEnded = false
    private var tookSound = false

    let sound = FeedHeardSound.track
    var onFrame: ((CVPixelBuffer) -> Void)?

    init(pool: VideoPlaybackController?, url: URL, rules: HeardSoundRules) {
        song = FeedSongPlayer(playback: pool)
        self.url = url
        self.rules = rules
    }

    func start() {
        rules.session.setWatching(true, by: self, readsRinger: true)
        // A clip handed back by its page is not this face's (#2798).
        FeedClipHandoff.forget()
        tookSound = rules.mayTakeSound
        // Back from the post's page (#2793): its track, where it is, at its
        // level — no new item from 0, no fade from silence.
        if let parked = FeedTrackHandoff.take(url: url) {
            song.volume = tookSound ? 1 : 0
            song.adopt(parked)
            song.play(url)
            return
        }
        song.volume = 0
        song.play(url)
        if tookSound { fadeSound(to: 1, over: HeardClipPlayback.fadeIn) }
    }

    func fadeSound(to level: Float, over duration: TimeInterval) {
        guard tookSound else { return }
        let song = song
        fader.fade(to: level, over: duration) { song.volume = $0 }
    }

    func makeLiveView() -> UIView? { nil }

    /// The viewer's mute moved (#2929): the track plays on, faded to silence
    /// or back in.
    func soundChoiceChanged() {
        guard !hasEnded else { return }
        let takes = rules.mayTakeSound
        guard takes != tookSound else { return }
        let song = song
        if takes {
            tookSound = true
            fadeSound(to: 1, over: HeardClipPlayback.fadeIn)
        } else {
            fader.fade(to: 0, over: HeardClipPlayback.fadeOut) { song.volume = $0 }
            tookSound = false
        }
    }

    /// The song pauses where it is (`FeedSongPlayer.play(nil)` keeps it).
    func hold() {
        guard !hasEnded else { return }
        let song = song
        // Silent, so `playOn` fades in from 0.
        fader.fade(to: 0, over: 0) { song.volume = $0 }
        song.play(nil)
    }

    func playOn() {
        guard !hasEnded else { return }
        tookSound = rules.mayTakeSound
        song.volume = 0
        song.play(url)
        if tookSound { fadeSound(to: 1, over: HeardClipPlayback.fadeIn) }
    }

    // MARK: FeedPlaybackWarm

    /// A track has no picture to carry: the hero flies the face's cover.
    var hasPicture: Bool { false }
    func mirror(onto surface: UIView) -> Bool { false }
    func resume(at seconds: TimeInterval?) { song.play(url) }
    func pause() { song.play(nil) }
    func unmirror(from surface: UIView) {}

    #if DEBUG
    /// Its player. Tests.
    var debugSong: FeedSongPlayer { song }
    #endif

    /// Opened, the track is handed to the post's page still playing, where
    /// it is (#2793, `FeedTrackHandoff`): the page adopts it. Otherwise it
    /// fades out.
    func end(opened: Bool) {
        guard !hasEnded else { return }
        hasEnded = true
        rules.session.setWatching(false, by: self)
        let song = song
        // Opened while the map is muted (#2929): the track was silent, so
        // the page starts its own, heard — nothing to hand over.
        guard !opened || !rules.session.isMutedByChoice else {
            fader.finish()
            return song.stop()
        }
        guard !opened else {
            fader.finish()
            return FeedTrackHandoff.park(song)
        }
        fader.fade(to: 0, over: HeardClipPlayback.fadeOut, apply: { song.volume = $0 }) {
            song.stop()
        }
    }
}
