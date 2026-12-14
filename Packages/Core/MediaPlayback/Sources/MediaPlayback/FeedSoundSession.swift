import CoreModels
import AudioToolbox
import AVFoundation
import Foundation
import LaunchArguments
import QuartzCore

/// THE FEED'S SOUND (#1931, the owner 2026-10-30): Instagram's model, with no
/// in-app mute.
///
/// **The feed follows the device until the viewer presses a volume key; then
/// it is heard — until the phone is put on silent again.**
///
/// - At launch the session is `.ambient` (`VideoPlaybackController`): the
///   Ring/Silent switch silences it, and it mixes with other apps' audio.
/// - A volume key pressed while a feed plays turns the sound ON. The ringer
///   is read at the key (#2185): on a silent phone the pool's session becomes
///   `.playback`, heard through the switch; on a ringing one the `.ambient`
///   session is already heard and stays — a category change under a playing
///   clip cuts its sound and hitches its picture
///   (`VideoPlaybackController.settleAudioSession`).
/// - Putting the phone on silent again turns it OFF (the owner, 2026-10-30,
///   as Instagram does): back to `.ambient`, which the switch silences, and
///   a volume key turns it on again (`RingerProbe`).
/// - Never over another app's audio: with music playing, a volume key is
///   about that music, and the feed stays `.ambient`, mixed.
///
/// ⚠️ THE SILENT SWITCH CANNOT BE READ (Apple QA1692), and there is no
/// volume-key API. What is observed is `AVAudioSession.outputVolume` (public,
/// key-value observable): a key moves it. Known limits — at the top of the
/// range volume up moves nothing (and at zero volume down), so the viewer
/// presses the other key; the simulator reports no change; and if a future
/// iOS stops reporting it, the feed simply stays `.ambient` — it fails safe,
/// towards silence. The viewer's volume is never moved to make the keys
/// detectable.
@MainActor
public final class FeedSoundSession {
    /// The app's one session: every feed screen reads and watches it.
    public static let shared = FeedSoundSession()

    /// Whether the viewer turned the sound on this launch (a volume key).
    public private(set) var isTurnedOn = false

    /// Posted on the main queue when the sound is turned on.
    public static let didTurnOn = Notification.Name("FeedSoundSession.didTurnOn")
    /// Posted on the main queue when `playsThroughSilentSwitch` became true:
    /// the key's ringer read said silent.
    public static let didNeedPlayThrough = Notification.Name("FeedSoundSession.didNeedPlayThrough")

    /// Whether the sound turned on must play through the silent switch
    /// (#2185): the ringer read at the key said SILENT, where nothing was
    /// heard before — so the session's switch to `.playback` cuts nothing.
    /// False on a ringing phone, whose `.ambient` session is already heard:
    /// the key turns the sound on in the state only, and putting the phone on
    /// silent later turns it off anyway (#1931's rule), as `.ambient` does on
    /// its own. A check that fails reads "ringing": towards silence.
    public private(set) var playsThroughSilentSwitch = false
    /// Which turn-on the ringer read at the key answers for: a read landing
    /// after the sound went off, or on again, is dropped.
    private var keyReadGeneration = 0
    /// Posted on the main queue when the phone was put on silent again.
    public static let didTurnOff = Notification.Name("FeedSoundSession.didTurnOff")
    /// Posted on the main queue when `isHeard` changed without a volume key:
    /// the switch moved while the sound follows the device.
    public static let audibilityDidChange = Notification.Name("FeedSoundSession.audibilityDidChange")

    /// Whether the feed is heard now (#483): the sound turned on, or, before
    /// any volume key, a phone that rings, which hears the `.ambient` session.
    ///
    /// ⚠️ FOR WHAT MAKES THE SESSION `.playback` WITHOUT A KEY: Background
    /// Play and Picture in Picture. Under `.playback` the silent switch no
    /// longer silences, so on a silent phone they would be the first thing
    /// heard. The ringer is read for them while the sound follows the device
    /// (`setWatching(_:by:readsRinger:)`), and never over another app's
    /// audio, which `.playback` would stop.
    public var isHeard: Bool {
        !voiceHoldsFloor && (isTurnedOn || (ringsWhileFollowing == true && !readsOtherAudio()))
    }

    /// The viewer muted the map's sound (#2929, `SoundChoice` in CoreStorage,
    /// set by the composition root): the map's heard post plays silent
    /// meanwhile. A post opened from the map plays its sound — opening it is
    /// the viewer's own act (the owner 2026-12-15) — and the map is as muted
    /// as before when they come back. Not a feed mute (#1931 keeps none): the
    /// speaker lives on the map, and a volume key, the viewer reaching for the
    /// sound, lifts it (`onKeyUnmute`).
    public private(set) var isMutedByChoice = false

    /// A volume key lifted the viewer's mute (`isMutedByChoice`): the owner
    /// of the choice records it — for a teen, for this launch only.
    public var onKeyUnmute: (@MainActor () -> Void)?

    /// The viewer's choice, from its owner. Posts `audibilityDidChange`: the
    /// screens that hear the feed ask again.
    public func setMutedByChoice(_ muted: Bool) {
        guard muted != isMutedByChoice else { return }
        isMutedByChoice = muted
        settleWatch()
        NotificationCenter.default.post(name: Self.audibilityDidChange, object: self)
    }

    /// A voice holds the floor (#2207): a voice post or a voice message plays,
    /// or a take records (VoiceKit's `VoiceAudioFocus`). The feed — the clip
    /// pool, the song — is not heard meanwhile, and comes back when it lets
    /// go, under the same rules as before. MediaPlayback does not import
    /// VoiceKit: the names are CoreModels' `AudioFocus`, which both read.
    public private(set) var voiceHoldsFloor = false

    /// The voice engine's floor (`AudioFocus`, #2373).
    public static let voiceTakesFloor = AudioFocus.voiceDidTake
    public static let voiceReleasesFloor = AudioFocus.voiceDidRelease

    private var floorObservers: [NSObjectProtocol] = []

    /// Listens for a voice taking and releasing the floor, on `center`.
    public func followVoiceFloor(on center: NotificationCenter = .default) {
        guard floorObservers.isEmpty else { return }
        for (name, holds) in [(Self.voiceTakesFloor, true), (Self.voiceReleasesFloor, false)] {
            floorObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setVoiceHoldsFloor(holds) }
            })
        }
    }

    func setVoiceHoldsFloor(_ holds: Bool) {
        guard holds != voiceHoldsFloor else { return }
        voiceHoldsFloor = holds
        NotificationCenter.default.post(name: Self.audibilityDidChange, object: self)
    }

    /// What the last ringer check read while the sound follows the device:
    /// true when the phone rings; nil before any.
    private var ringsWhileFollowing: Bool?
    /// The watchers that need the ringer read while the sound is off.
    private var ringerReaders: Set<ObjectIdentifier> = []

    /// The volume's observation while listening — a token kept alive.
    private var observation: AnyObject?
    /// The ringer's checks while the sound is on — a token kept alive.
    private var ringerTicks: AnyObject?
    /// Whether a ringer check is under way.
    private var isProbing = false
    /// What the last ringer check read since the sound was turned on: nil
    /// before the first.
    private var lastReadSilent: Bool?
    private let readsOtherAudio: @MainActor () -> Bool
    private let startsObserving: (@escaping @MainActor () -> Void) -> AnyObject?
    private let probesSilent: @MainActor (@escaping @MainActor @Sendable (Bool) -> Void) -> Void
    private let startsTicking: (@escaping @MainActor () -> Void) -> AnyObject?

    /// - Parameters:
    ///   - otherAudioPlaying: whether another app's audio holds the speaker.
    ///   - observe: starts observing the system volume; the default observes
    ///     `AVAudioSession.outputVolume`. Tests pass their own and report a
    ///     change through `volumeDidChange()`.
    ///   - probeSilent: tells whether the phone is on silent (`RingerProbe`).
    ///   - tick: starts the ringer's checks while the sound is on, once a
    ///     second by default.
    public init(
        otherAudioPlaying: @escaping @MainActor () -> Bool = {
            let session = AVAudioSession.sharedInstance()
            return session.isOtherAudioPlaying || session.secondaryAudioShouldBeSilencedHint
        },
        observe: @escaping (@escaping @MainActor () -> Void) -> AnyObject? = { changed in
            let session = AVAudioSession.sharedInstance()
            // ⚠️ `outputVolume` reports only while the session is ACTIVE: on a
            // silent phone before anything plays, the first key would go
            // unseen. Active under `.ambient`, which mixes — another app's
            // music keeps playing.
            try? session.setActive(true)
            return session.observe(\.outputVolume, options: [.new]) { _, _ in
                Task { @MainActor in changed() }
            }
        },
        probeSilent: @escaping @MainActor (@escaping @MainActor @Sendable (Bool) -> Void) -> Void = RingerProbe.probe,
        tick: @escaping (@escaping @MainActor () -> Void) -> AnyObject? = { fire in
            // In the common modes: a feed being scrolled still checks.
            let timer = Timer(timeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { fire() }
            }
            RunLoop.main.add(timer, forMode: .common)
            return timer
        }
    ) {
        readsOtherAudio = otherAudioPlaying
        startsObserving = observe
        probesSilent = probeSilent
        startsTicking = tick
    }

    /// Whether a volume key is listened for now.
    public var isWatching: Bool { observation != nil }

    /// The feed screens that own the sound now: on screen, in the
    /// foreground, playing. Per screen, so one leaving under another that
    /// arrived does not stop the other's watch.
    private var watchers: Set<ObjectIdentifier> = []

    /// Listens for a volume key while a feed screen is on screen, in the
    /// foreground, with its sound playing — and only until the sound is on.
    /// `readsRinger`: the screen needs `isHeard` before any key (Background
    /// Play or Picture in Picture is on), so the ringer is read meanwhile.
    public func setWatching(_ watching: Bool, by owner: AnyObject, readsRinger: Bool = false) {
        let key = ObjectIdentifier(owner)
        if watching { watchers.insert(key) } else { watchers.remove(key) }
        let readerBefore = !ringerReaders.isDisjoint(with: watchers)
        if watching, readsRinger { ringerReaders.insert(key) } else { ringerReaders.remove(key) }
        settleWatch()
        // A reader arriving reads at once: the first tick is a second away,
        // and the app may leave before it.
        if !isTurnedOn, !readerBefore, !ringerReaders.isDisjoint(with: watchers) { checkRinger() }
    }

    /// What is listened for now: a volume key while the sound is off, the
    /// ringer while it is on — and nothing with no feed playing.
    private func settleWatch() {
        // Muted by the viewer's choice, a key is listened for even with the
        // sound on: it lifts the mute (#2929).
        if watchers.isEmpty || (isTurnedOn && !isMutedByChoice) {
            observation = nil
        } else if observation == nil {
            observation = startsObserving { [weak self] in self?.volumeDidChange() }
        }
        let readsRinger = isTurnedOn || !ringerReaders.isDisjoint(with: watchers)
        if watchers.isEmpty || !readsRinger {
            stopRingerTicks()
        } else if ringerTicks == nil {
            ringerTicks = startsTicking { [weak self] in self?.checkRinger() }
        }
    }

    private func stopRingerTicks() {
        (ringerTicks as? Timer)?.invalidate()
        ringerTicks = nil
    }

    /// One ringer check, unless one is under way.
    func checkRinger() {
        guard !isProbing, isTurnedOn || !ringerReaders.isDisjoint(with: watchers) else { return }
        isProbing = true
        probesSilent { [weak self] silent in
            guard let self else { return }
            isProbing = false
            if isTurnedOn {
                ringerRead(silent: silent)
            } else {
                followingRingerRead(silent: silent)
            }
        }
    }

    /// The ringer while the sound follows the device: what `isHeard` reads.
    func followingRingerRead(silent: Bool) {
        guard !isTurnedOn, ringsWhileFollowing != !silent else { return }
        ringsWhileFollowing = !silent
        NotificationCenter.default.post(name: Self.audibilityDidChange, object: self)
    }

    /// ⚠️ A CHANGE TO SILENT, NEVER THE STATE. A phone already on silent is
    /// where a volume key matters most — the viewer reaching for the sound
    /// through the switch — and reading "silent" there would turn it off a
    /// second after the key. Only the switch moving from ring to silent, with
    /// the sound on, turns it off.
    func ringerRead(silent: Bool) {
        guard isTurnedOn else { return }
        defer { lastReadSilent = silent }
        guard silent, lastReadSilent == false else { return }
        ringerWentSilent()
    }

    /// The phone was put on silent with the sound on: off again, and the
    /// next volume key turns it back on.
    private func ringerWentSilent() {
        isTurnedOn = false
        playsThroughSilentSwitch = false
        keyReadGeneration += 1
        lastReadSilent = nil
        ringsWhileFollowing = false
        settleWatch()
        NotificationCenter.default.post(name: Self.didTurnOff, object: self)
    }

    /// The system volume moved: a volume key. Turns the sound on for the
    /// session, unless another app's audio is what the key was about.
    ///
    /// ⚠️ THE CATEGORY CHANGES ONLY WHERE NOTHING IS HEARD (#2185). The key
    /// used to switch the session to `.playback` at once, under the playing
    /// clip: iOS reconfigured the output, the sound cut out and the picture,
    /// synced to its audio clock, jumped — once per launch, at the first key.
    /// Now the ringer is read at the key (`RingerProbe`: a silent phone
    /// answers in under 0.1 s, a ringing one in 0.4 s, and nothing has to
    /// change meanwhile), and only a silent answer asks for `.playback`.
    public func volumeDidChange() {
        guard !readsOtherAudio() else { return }
        // A key while the viewer's choice mutes the map: the viewer reaching
        // for the sound (#2929). The choice's owner records it, then sets it
        // here; the key turns the sound on as any key does.
        if isMutedByChoice {
            onKeyUnmute?()
            setMutedByChoice(false)
        }
        guard !isTurnedOn else { return }
        isTurnedOn = true
        playsThroughSilentSwitch = false
        lastReadSilent = nil
        keyReadGeneration += 1
        settleWatch()
        NotificationCenter.default.post(name: Self.didTurnOn, object: self)
        readRingerAtKey(generation: keyReadGeneration)
    }

    /// The ringer at the key: a silent phone needs the sound played through
    /// the switch; a ringing one, nothing. Also the first read of the ringer's
    /// checks, so ring → silent from here on turns the sound off.
    private func readRingerAtKey(generation: Int) {
        probesSilent { [weak self] silent in
            guard let self, isTurnedOn, generation == keyReadGeneration else { return }
            if lastReadSilent == nil { lastReadSilent = silent }
            guard silent, !playsThroughSilentSwitch else { return }
            playsThroughSilentSwitch = true
            NotificationCenter.default.post(name: Self.didNeedPlayThrough, object: self)
        }
    }

    /// Whether the ringer is being checked now. Tests.
    var isCheckingRinger: Bool { ringerTicks != nil }

    #if DEBUG
    /// Tests start from a fresh launch.
    public func debugReset() {
        isTurnedOn = false
        isMutedByChoice = false
        playsThroughSilentSwitch = false
        keyReadGeneration += 1
        ringsWhileFollowing = nil
        ringerReaders = []
        observation = nil
        stopRingerTicks()
        watchers = []
    }
    #endif
}

/// Whether the phone is on silent (#1931), with public API only.
///
/// ⚠️ THE SWITCH ITSELF CANNOT BE READ (Apple QA1692). What can: a system
/// sound obeys the Ring/Silent switch whatever the app's session, and on
/// silent the system skips it, calling its completion AT ONCE. So a short
/// silent sound is played, and a completion well before its length means the
/// phone is on silent. Nothing is ever heard: the sound is silence.
///
/// Known limits, filmed on a device: if a future iOS calls the completion at
/// once either way, every check reads "silent" and the sound turns off after
/// a second — towards silence, the safe side; if it never calls it, the
/// check never ends and the sound stays on until relaunch.
public enum RingerProbe {
    /// The silent sound's length, and the completion's floor under which the
    /// sound was skipped.
    static let soundLength: Double = 0.4
    static let skippedBelow: CFTimeInterval = 0.1

    /// The silent sound, written once to the caches; nil if it could not be.
    private static let soundID: SystemSoundID? = makeSound()

    /// Calls `done` on the main actor with whether the phone is on silent.
    @MainActor public static func probe(_ done: @escaping @MainActor @Sendable (Bool) -> Void) {
        // No sound to time: the switch cannot be read, so it reads "ringing"
        // and the sound stays as the viewer set it.
        guard let soundID else { return done(false) }
        let start = CACurrentMediaTime()
        AudioServicesPlaySystemSoundWithCompletion(soundID, completion(start: start, done))
    }

    /// ⚠️ BUILT OUTSIDE THE MAIN ACTOR, ON PURPOSE: the system calls the
    /// completion on its own thread, and a closure written in main-actor
    /// code is main-actor isolated — Swift 6 traps when it runs elsewhere.
    private nonisolated static func completion(
        start: CFTimeInterval, _ done: @escaping @MainActor @Sendable (Bool) -> Void
    ) -> @Sendable () -> Void {
        { [done] in
            let elapsed = CACurrentMediaTime() - start
            Task { @MainActor in
                #if DEBUG
                if LaunchArgument.soundLog.isPassed() {
                    print(String(format: "[sound] ringer check %.3f s → %@", elapsed, elapsed < skippedBelow ? "silent" : "ringing"))
                }
                #endif
                done(elapsed < skippedBelow)
            }
        }
    }

    /// A mono 16-bit WAV of silence, `soundLength` long.
    private nonisolated static func makeSound() -> SystemSoundID? {
        let rate = 44_100
        let samples = Int(Double(rate) * soundLength)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + samples * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(samples * 2))
        data.append(Data(count: samples * 2))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ringer-probe.wav")
        guard (try? data.write(to: url)) != nil else { return nil }
        var id: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &id) == noErr else { return nil }
        return id
    }
}
