import AVFoundation
import Testing
@testable import MediaPlayback

/// A hero flight's leases (#2926): at most two players outside the pool's
/// budget, never reclaimed while leased, given back when the flight lands or
/// is abandoned.
@MainActor
struct HeroPlayerLeaseTests {
    private struct StubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    private static func clip(_ name: String) -> URL { URL(string: "mock://video/lease-\(name)")! }

    /// A pool at `capacity`, every surface of its working set playing a clip.
    private static func fullPool(capacity: Int = 2) async -> (VideoPlaybackController, [VideoRenderView]) {
        let pool = VideoPlaybackController(source: StubSource(), poolSize: capacity, capacity: capacity)
        var views: [VideoRenderView] = []
        for index in 0..<capacity {
            let view = VideoRenderView()
            await pool.play(clip("\(index)"), in: view, scope: "post-\(index)")
            views.append(view)
        }
        return (pool, views)
    }

    @Test func aFlightHoldsTwoPlayersAtMostBeyondTheBudget() async {
        let (pool, views) = await Self.fullPool()
        let extra = [VideoRenderView(), VideoRenderView(), VideoRenderView()]
        for (index, view) in extra.enumerated() {
            await pool.play(Self.clip("extra-\(index)"), in: view, scope: "extra-\(index)")
        }
        #expect(pool.heroLeaseCeiling == pool.capacity + 2)

        let first = pool.leaseHeroPlayer(drawnBy: extra[0])
        let second = pool.leaseHeroPlayer(drawnBy: extra[1])
        #expect(first != nil && second != nil)
        #expect(pool.leaseHeroPlayer(drawnBy: extra[2]) == nil, "a third lease went past the ceiling")
        #expect(pool.heroLeaseCount == 2)
        #expect(pool.leaseHeroPlayer(drawnBy: extra[0]) == nil, "one player was leased twice")

        for view in views + extra { pool.stop(view) }
        if let first { pool.endHeroLease(first) }
        if let second { pool.endHeroLease(second) }
    }

    @Test func aLeasedPlayerCountsInNoBudgetUntilItsLeaseEnds() async throws {
        let (pool, views) = await Self.fullPool()
        #expect(pool.activePlayerCount == 2)
        let lease = try #require(pool.leaseHeroPlayer(drawnBy: views[0]))
        #expect(pool.activePlayerCount == 1, "the leased player still counts in the grids' budget")

        pool.endHeroLease(lease)
        #expect(pool.activePlayerCount == 2, "given back, it counts again")
        #expect(pool.hasPlayer(in: views[0]), "its owner lost it")
        for view in views { pool.stop(view) }
    }

    @Test func aLeasedPlayerIsNeverReclaimedWhenItsOwnerLeaves() async throws {
        let (pool, views) = await Self.fullPool()
        let card = VideoRenderView()
        #expect(pool.attachSurface(card, alongsideSurface: views[0]))
        let lease = try #require(pool.leaseHeroPlayer(drawnBy: card))
        let idle = pool.debugIdlePlayerCount

        pool.stop(views[0])
        #expect(pool.debugIdlePlayerCount == idle, "a leased player went back to the idle pool")
        #expect(card.boundPlayer?.currentItem != nil, "the flight's card lost its picture")

        // Played by another surface meanwhile, it is never handed over.
        let next = VideoRenderView()
        await pool.play(Self.clip("next"), in: next, scope: "next")
        #expect(next.boundPlayer !== card.boundPlayer)

        // The flight lands: with no owner left, the player retires.
        pool.endHeroLease(lease)
        #expect(pool.debugIdlePlayerCount == idle + 1)
        #expect(pool.heroLeaseCount == 0)
        for view in views + [next] { pool.stop(view) }
    }

    @Test func anAbandonedFlightGivesThePlayerBackSilent() async throws {
        let (pool, views) = await Self.fullPool()
        let lease = try #require(pool.leaseHeroPlayer(drawnBy: views[1]))
        pool.setHeroLeaseVolume(0.6, for: lease)
        #expect(pool.isMuted(in: views[1]) == false, "the flight's level is heard")

        pool.endHeroLease(lease)
        #expect(pool.isMuted(in: views[1]) == true, "a player nobody hears stayed audible after its flight")
        #expect(pool.hasPlayer(in: views[1]), "the owner lost its player at the abandon")
        for view in views { pool.stop(view) }
    }

    @Test func aLandingHandsTheSoundToTheAudibleSurface() async throws {
        let (pool, views) = await Self.fullPool()
        let lease = try #require(pool.leaseHeroPlayer(drawnBy: views[0]))
        pool.setHeroLeaseVolume(0.9, for: lease)
        pool.setAudibleSurface(views[0])
        pool.setAudibleVolume(1)

        pool.endHeroLease(lease)
        #expect(pool.isMuted(in: views[0]) == false, "the landing silenced the player it hears")
        pool.setAudibleSurface(nil)
        for view in views { pool.stop(view) }
    }

    @Test func theDepartingSoundIsTheOneHeardBesidesTheArrival() async throws {
        let (pool, views) = await Self.fullPool()
        pool.setAudibleSurface(views[0])
        let departing = try #require(pool.leaseDepartingSound(besides: views[1]))
        #expect(
            pool.leaseDepartingSound(besides: views[0]) == nil, "the arrival's own sound was leased as the departure's"
        )
        pool.endHeroLease(departing)
        pool.setAudibleSurface(nil)
        for view in views { pool.stop(view) }
    }
}
