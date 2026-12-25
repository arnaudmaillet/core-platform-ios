import AVFoundation
import LaunchArguments
import QuartzCore

extension VideoPlaybackController {
    /// What a player's current arrangement laid for its sound.
    ///
    /// ⚠️ **TIED TO THE ITEM, WEAKLY, NOT ONLY TO THE PLAYER.** The same player
    /// shows the file as shot while a trim handle is held (`showAsShot`), and
    /// that item has no song; a mix naming the song's track would be handed to
    /// an item that does not have it. The binding answers only while the item
    /// it was made for is the one playing.
    struct SoundBinding {
        weak var item: AVPlayerItem?
        let layout: VideoExporter.SoundtrackLayout
    }

    /// Lets the clip in `view` be heard, or silences it again. Returns whether
    /// a player took it.
    ///
    /// ⚠️ **EVERY PLAYER IS MUTED WHEN IT IS BOUND, UNDER AN `.ambient`
    /// SESSION** — `bindFresh` mutes whatever it binds — so a song laid under an
    /// edit could never be heard without this. A swapped item keeps the
    /// player's choice; a fresh bind starts silent again.
    ///
    /// ⚠️ **AND THE SESSION IS `.playback` WHILE ANY PLAYER HERE IS HEARD.** An
    /// `.ambient` session is silenced by the ring switch, so an author with the
    /// phone on silent would pick a song and hear nothing, with nothing on
    /// screen to say why. It goes back to `.ambient` — the category this
    /// controller sets for the whole app — when the last heard player is
    /// silenced or given back.
    @discardableResult
    public func setMuted(_ muted: Bool, in view: VideoRenderView) -> Bool {
        guard let player = watchedPlayer(in: view) else { return false }
        player.isMuted = muted
        let key = ObjectIdentifier(player)
        if muted {
            audiblePlayers.remove(key)
        } else {
            audiblePlayers.insert(key)
        }
        settleAudioSession()
        return true
    }

    /// Makes whatever plays in `view` the one clip the viewer hears, and
    /// silences the one heard before; nil silences it and hears nothing.
    ///
    /// A SURFACE, not a player, because the feed knows which page owns the
    /// screen and never which player is behind it: players are lent, parked,
    /// joined and handed between surfaces, and a fresh bind starts muted.
    /// Whatever arrives in `view` later is made audible as it is bound.
    ///
    /// ⚠️ **UNDER THE APP'S `.ambient` SESSION, ON PURPOSE.** Unlike
    /// `setMuted`, this never switches the session to `.playback`: a feed that
    /// starts talking on its own respects the ring switch and mixes with the
    /// music the viewer already has on. `setMuted` is for sound somebody asked
    /// for — an author auditioning the song they just picked.
    public func setAudibleSurface(_ view: VideoRenderView?) {
        audibleSurface = view
        refreshAudibleSurface()
        #if DEBUG
        traceSound("audible=\(view?.debugProducerName ?? "nil")"
            + " heard=\(surfaceHeardPlayer.map { VideoProducerLog.name($0) } ?? "-")")
        SoundCensusSampler.start(for: self)
        #endif
    }

    #if DEBUG
    /// `-sound-log`: who is heard, as the audible surface moves — and a census
    /// of every player's mute each time it changes (`debugSoundCensus`).
    static let tracesSound = LaunchArgument.soundLog.isPassed()

    func traceSound(_ message: @autoclosure () -> String) {
        guard Self.tracesSound else { return }
        print(String(format: "[sound] %.3f %@", CACurrentMediaTime(), message()))
    }
    #endif

    /// The heard clip's level, 0…1 (#1914): its screen's share of the
    /// viewport — full on the whole screen, silent at half, where the host
    /// pauses it. A clip handed to the surface later is heard at this level.
    public func setAudibleVolume(_ volume: Float) {
        audibleVolume = min(1, max(0, volume))
        // A hero flight's player is heard at the flight's level (#2926).
        guard !heroLeases.governsSound(of: surfaceHeardPlayer) else { return }
        surfaceHeardPlayer?.volume = heardLevel
    }

    /// The surface `setAudibleSurface` last named, if it is still alive.
    public var currentAudibleSurface: VideoRenderView? { audibleSurface }

    /// Keeps the player heard in `view` heard through the next surface named
    /// until that surface has a player bound (#2793, the map's heard clip
    /// opening into its page): the page names its surface BEFORE it joins
    /// the player, and hearing the empty surface muted the clip for that
    /// beat — the micro cut the owner heard at every open (2026-12-08,
    /// 40–150 ms on the recording's waveform). Once a player is bound there,
    /// the usual rule applies: that one is heard, any other goes quiet. Naming
    /// no surface (`setAudibleSurface(nil)`) still silences at once.
    public func carryAudible(from view: VideoRenderView) {
        guard let player = watchedPlayer(in: view), player === surfaceHeardPlayer else { return }
        audibleCarry = player
    }

    /// Hands the clip in `view` — a screen leaving for good, before it pauses
    /// its page — to `carrier`, an offscreen surface that joins the same
    /// player and is heard (#2798, the map's heard clip closing back onto the
    /// map): `view` holds a still, paused to its owner, so the page's pause
    /// that follows stops nothing, and the clip runs on where it is, at the
    /// level it had — never paused and played again, which the device heard
    /// as a 100–190 ms cut. Whoever takes the carrier over joins the player
    /// and lets the carrier go; nobody taking it, its keeper pauses and
    /// silences it. False when `view` has no player.
    @discardableResult
    public func handAudible(from view: VideoRenderView, to carrier: VideoRenderView) -> Bool {
        guard watchedPlayer(in: view) != nil, attachSurface(carrier, alongsideSurface: view) else { return false }
        let key = ObjectIdentifier(view)
        pausedSurfaces.insert(key)
        holdStill(key: key, view: view)
        setAudibleSurface(carrier)
        return true
    }

    /// Re-applies the audible surface to the player behind it now. Called by
    /// `setAudibleSurface` and by every bind to that surface.
    func refreshAudibleSurface() {
        let target = audibleSurface.flatMap { watchedPlayer(in: $0) }
        // A named surface with nothing bound yet: the carried player plays on
        // heard until something binds there (`carryAudible`).
        if target == nil, audibleSurface != nil, let carried = audibleCarry, carried === surfaceHeardPlayer {
            return
        }
        audibleCarry = nil
        // The one heard before goes quiet — unless somebody asked for it by
        // name (`setMuted`), which this does not get to overrule.
        if let previous = surfaceHeardPlayer, previous !== target,
           !audiblePlayers.contains(ObjectIdentifier(previous)) {
            // Remembered a moment: the sound of a screen being left, which a
            // hero flight built right after may still cross-fade (#2926).
            noteSilenced(previous)
            if !heroLeases.governsSound(of: previous) {
                previous.isMuted = true
                previous.volume = 1
            }
        }
        // ⚠️ A HERO FLIGHT'S PLAYER IS HEARD AT THE FLIGHT'S LEVEL (#2926):
        // its sound rides the picture's blend until the lease ends, whoever
        // names a surface meanwhile.
        if !heroLeases.governsSound(of: target) {
            target?.isMuted = false
            target?.volume = heardLevel
        }
        surfaceHeardPlayer = target
    }

    /// Whether the clip in `view` is silenced; nil when nothing is bound.
    public func isMuted(in view: VideoRenderView) -> Bool? {
        watchedPlayer(in: view)?.isMuted
    }

    /// Whether the item playing in `view` carries a song.
    public func carriesSoundtrack(in view: VideoRenderView) -> Bool {
        guard let player = watchedPlayer(in: view) else { return false }
        return binding(for: player) != nil
    }

    /// Sets the song's level and the film's own, live, on the arrangement
    /// playing in `view` — both 0...1. Returns whether an arrangement took them:
    /// false when nothing is bound, or the item carries no song.
    ///
    /// ⚠️ **THE ITEM'S `audioMix` IS REPLACED, NOT EDITED.** An item copies the
    /// mix it is given, so the only way to change a level is a new mix — built
    /// from the same layout the arrangement was, so the film's dips come back at
    /// the new level, and with constant levels only.
    @discardableResult
    public func setMixLevels(music: Double, original: Double, in view: VideoRenderView) -> Bool {
        guard let player = watchedPlayer(in: view), let item = player.currentItem,
              let layout = binding(for: player)
        else { return false }
        item.audioMix = layout.mix(music: music, original: original)
        return true
    }

    /// Records what `player`'s new item laid for its sound — nil when it laid
    /// no song. Called by `load` once the item is in.
    func adoptSound(_ layout: VideoExporter.SoundtrackLayout?, on player: AVPlayer) {
        let key = ObjectIdentifier(player)
        guard let layout, let item = player.currentItem else {
            soundBindings.removeValue(forKey: key)
            return
        }
        soundBindings[key] = SoundBinding(item: item, layout: layout)
    }

    /// Forgets everything about `player`'s sound, and silences it. Called by
    /// `retire`: a pooled player is lent to the next clip muted, and a player
    /// given back is no longer a reason for the session to play through the
    /// ring switch.
    func forgetSound(of player: AVPlayer) {
        let key = ObjectIdentifier(player)
        soundBindings.removeValue(forKey: key)
        player.isMuted = true
        if surfaceHeardPlayer === player { surfaceHeardPlayer = nil }
        // A clip given back is no longer one to keep on the Lock Screen.
        if backgroundPlayer === player { endBackgroundPlayback() }
        if audiblePlayers.remove(key) != nil {
            settleAudioSession()
        }
    }

    private func binding(for player: AVPlayer) -> VideoExporter.SoundtrackLayout? {
        guard let bound = soundBindings[ObjectIdentifier(player)], let item = bound.item,
              item === player.currentItem
        else { return nil }
        return bound.layout
    }

    /// `.playback` while a player is heard by name (`setMuted`), kept playing
    /// in the background, readied for Picture in Picture (#483), or once the
    /// viewer turned the feed's sound on with a volume key ON A SILENT PHONE
    /// (#1931, #2185, `FeedSoundSession.playsThroughSilentSwitch`); `.ambient`
    /// otherwise — the feed follows the device, and a ringing phone already
    /// hears it.
    ///
    /// ⚠️ A CATEGORY CHANGE UNDER A PLAYING CLIP IS HEARD (#2185): iOS
    /// reconfigures the output, the sound cuts and the picture hitches. So the
    /// key on a ringing phone changes nothing here; Background Play and Picture
    /// in Picture still switch at their own moment.
    ///
    /// ⚠️ NEVER UNDER A VOICE OR A TAKE (#3173): the session is theirs until
    /// they let the floor go, and `followFloor` comes back here then.
    func settleAudioSession() {
        guard !feedSound.focus.isTaken else { return }
        let session = AVAudioSession.sharedInstance()
        let quiet = audiblePlayers.isEmpty && backgroundPlayer == nil && pictureInPicture == nil
            && !feedSound.playsThroughSilentSwitch
        let wanted: AVAudioSession.Category = quiet ? .ambient : .playback
        guard session.category != wanted || session.mode == .spokenAudio else { return }
        try? session.setCategory(wanted, mode: .moviePlayback)
    }
}

#if DEBUG
/// `-sound-log`'s census, sampled once a second and printed only when it
/// CHANGES — so what is still talking after a screen has gone (a close lands
/// ~0.5 s later, and a grid starts its rows after that) is in the log even
/// when nobody calls `setAudibleSurface` again, which is exactly the defect
/// this exists to show.
@MainActor
private enum SoundCensusSampler {
    private static var isRunning = false

    static func start(for controller: VideoPlaybackController) {
        guard VideoPlaybackController.tracesSound, !isRunning else { return }
        isRunning = true
        var last: [String] = []
        // Never invalidated: a DEBUG instrument for the one pool the app
        // keeps for its whole life.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak controller] _ in
            MainActor.assumeIsolated {
                guard let controller else { return }
                let census = controller.debugSoundCensus()
                guard census != last else { return }
                last = census
                controller.traceSound("census (\(census.count) players)")
                for line in census { controller.traceSound("census \(line)") }
            }
        }
    }
}
#endif
