import AVFoundation
import LaunchArguments
import QuartzCore

/// A hero flight's hold on one player of the pool (#2926).
///
/// Opaque on purpose: the flight never names a player, only the surface it
/// draws through (`VideoPlaybackController.leaseHeroPlayer(drawnBy:)`).
public struct HeroPlayerLease: Hashable, Sendable {
    let token: Int
}

/// The pool's hero leases, as bookkeeping (#2926).
///
/// A flight's two ends can both be live — the page it leaves and the face or
/// page it lands on — so it may hold up to `limit` players OUTSIDE the
/// working set: a leased player is never retired, evicted or handed to
/// another clip, and it counts in no budget (`activePlayerCount`, the grids'
/// `capacity` maths). The pool's hard ceiling is therefore `capacity + limit`.
struct HeroLeaseLedger {
    /// How many players one flight may hold: its two ends.
    static let limit = 2

    struct Entry {
        let token: Int
        let player: AVPlayer
        /// The loan that keeps the player out of every retire path: an
        /// `activePlayers` entry under a surface nobody draws through.
        let holder: VideoRenderView
        /// The level the flight sets for this player, when it governs its
        /// sound (`setHeroLeaseVolume`): the audible surface leaves it alone.
        var volume: Float?
    }

    private(set) var entries: [Entry] = []
    /// The player the audible surface silenced last, and when — the sound a
    /// screen being left had a moment ago (`leaseDepartingSound`).
    weak var recentlySilenced: AVPlayer?
    var silencedAt: CFTimeInterval = 0

    var count: Int { entries.count }
    var isFull: Bool { entries.count >= Self.limit }

    func holds(_ player: AVPlayer) -> Bool { entries.contains { $0.player === player } }

    func governsSound(of player: AVPlayer?) -> Bool {
        guard let player else { return false }
        return entries.contains { $0.player === player && $0.volume != nil }
    }

    func entry(_ lease: HeroPlayerLease) -> Entry? { entries.first { $0.token == lease.token } }

    mutating func add(_ entry: Entry) { entries.append(entry) }

    mutating func remove(_ lease: HeroPlayerLease) -> Entry? {
        guard let index = entries.firstIndex(where: { $0.token == lease.token }) else { return nil }
        return entries.remove(at: index)
    }

    mutating func setVolume(_ volume: Float, for lease: HeroPlayerLease) {
        guard let index = entries.firstIndex(where: { $0.token == lease.token }) else { return }
        entries[index].volume = volume
    }
}

// Hero leases (#2926): the flight's players, held outside the pool's budget.
extension VideoPlaybackController {
    /// How many players one hero flight may hold outside `capacity`.
    public static let heroLeaseLimit = HeroLeaseLedger.limit

    /// The most players the pool holds while its surfaces keep to their
    /// budget: the working set, plus a flight's two ends.
    public var heroLeaseCeiling: Int { capacity + Self.heroLeaseLimit }

    /// How many players hero flights hold right now.
    public var heroLeaseCount: Int { heroLeases.count }

    /// The loans of leased players, left out of `activePlayerCount`.
    var heroLeasedLoanCount: Int {
        activePlayers.values.filter { heroLeases.holds($0) }.count
    }

    /// Leases the player `view` draws — its own loan or one it joined — for a
    /// hero flight. Nil when both slots are taken (the flight keeps its
    /// still), when `view` draws nothing, or when that player is leased
    /// already.
    ///
    /// ⚠️ LEASED, A PLAYER IS NEVER RECLAIMED: the lease files a loan of its
    /// own under a holder nobody draws through, so every path that retires a
    /// player whose last loan went (`detach`, the dead-surface sweep) finds it
    /// still in use, and it is never re-pointed at another clip. Its owner may
    /// leave meanwhile; the lease's end then retires it.
    public func leaseHeroPlayer(drawnBy view: VideoRenderView) -> HeroPlayerLease? {
        guard let player = watchedPlayer(in: view) else { return nil }
        return lease(player, label: view.debugLabelOrAnonymous)
    }

    /// Leases the sound the screen being left is heard by, besides
    /// `arrival`'s player: the player heard now, or the one silenced in the
    /// last half second — a pushed screen names its surface as it appears,
    /// before the flight is built. Nil when there is none, or no slot.
    public func leaseDepartingSound(besides arrival: VideoRenderView) -> HeroPlayerLease? {
        let arriving = watchedPlayer(in: arrival)
        let recent = CACurrentMediaTime() - heroLeases.silencedAt < Self.departingSoundWindow
            ? heroLeases.recentlySilenced : nil
        let candidates = [surfaceHeardPlayer, recent].compactMap { $0 }
        guard let player = candidates.first(where: { $0 !== arriving && $0.currentItem != nil }) else { return nil }
        return lease(player, label: "departing-sound")
    }

    /// How recent a silenced sound may be to still be the departing one.
    static let departingSoundWindow: CFTimeInterval = 0.5

    private func lease(_ player: AVPlayer, label: String) -> HeroPlayerLease? {
        guard !heroLeases.holds(player) else { return nil }
        guard !heroLeases.isFull else {
            traceLease("REFUSED \(label): \(heroLeases.count) held")
            return nil
        }
        let holder = VideoRenderView()
        #if DEBUG
        holder.debugLabel = "hero-lease"
        #endif
        let key = ObjectIdentifier(holder)
        activePlayers[key] = player
        surfaces[key] = WeakSurface(view: holder)
        let token = nextGenerationToken()
        heroLeases.add(HeroLeaseLedger.Entry(token: token, player: player, holder: holder, volume: nil))
        traceLease("TAKEN \(label) \(VideoProducerLog.name(player)) held=\(heroLeases.count)")
        return HeroPlayerLease(token: token)
    }

    /// The flight's level for a leased player's sound, 0…1: heard directly,
    /// whoever the audible surface names, until the lease ends.
    public func setHeroLeaseVolume(_ volume: Float, for lease: HeroPlayerLease) {
        guard let entry = heroLeases.entry(lease) else { return }
        let level = min(1, max(0, volume))
        heroLeases.setVolume(level, for: lease)
        entry.player.isMuted = level <= 0
        entry.player.volume = level
    }

    /// Ends a lease — the flight landed, or was abandoned. The player goes
    /// back to its owner and counts in the budget again; with no owner left,
    /// it retires. Its sound goes back to the audible surface's rules: heard
    /// at the pool's level if that surface draws it, silent otherwise.
    public func endHeroLease(_ lease: HeroPlayerLease) {
        guard let entry = heroLeases.remove(lease) else { return }
        traceLease("ENDED \(VideoProducerLog.name(entry.player)) held=\(heroLeases.count)")
        if entry.player === surfaceHeardPlayer {
            entry.player.isMuted = false
            entry.player.volume = audibleVolume
        } else if entry.volume != nil, !audiblePlayers.contains(ObjectIdentifier(entry.player)) {
            entry.player.isMuted = true
            entry.player.volume = 1
        }
        stop(entry.holder)
    }

    /// Whether the clip `view` draws is the one the audible surface hears.
    public func isHeard(playerOf view: VideoRenderView) -> Bool {
        guard let player = watchedPlayer(in: view) else { return false }
        return audibleSurface.flatMap { watchedPlayer(in: $0) } === player
    }

    /// A player the audible surface stops hearing: remembered a moment, the
    /// departing sound a flight built right after may lease.
    func noteSilenced(_ player: AVPlayer) {
        heroLeases.recentlySilenced = player
        heroLeases.silencedAt = CACurrentMediaTime()
    }

    private func traceLease(_ message: @autoclosure () -> String) {
        #if DEBUG
        guard LaunchArgument.zoomLiveLog.isPassed() else { return }
        print(String(format: "[zoom-live] %.3f hero lease %@", CACurrentMediaTime(), message()))
        #endif
    }
}
