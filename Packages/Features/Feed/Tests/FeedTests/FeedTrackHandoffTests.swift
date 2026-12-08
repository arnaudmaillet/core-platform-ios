import AVFoundation
import Foundation
import MediaPlayback
import Testing
@testable import Feed

/// A post's track handed between the map's heard face and the post's page
/// (#2793, the owner 2026-12-08): one playback, the same player, never a new
/// item from 0 — at the tap and at the dismiss.
@MainActor
@Suite(.serialized)
struct FeedTrackHandoffTests {
    private static let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("track-2793.m4a")
    private static let other = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("other-2793.m4a")

    private static func rules() -> HeardSoundRules {
        var rules = HeardSoundRules(session: FeedSoundSession(
            otherAudioPlaying: { false }, observe: { _ in nil }, tick: { _ in nil }
        ))
        rules.otherAudioPlaying = { false }
        return rules
    }

    /// Adopting takes the other's player as it is — the same AVPlayer, its
    /// track — at the adopter's level, and leaves the other empty.
    @Test func adoptingTakesThePlayerAsItIs() {
        let map = FeedSongPlayer()
        map.play(Self.url)
        let player = map.debugPlayer
        let page = FeedSongPlayer()
        page.volume = 0.7
        page.adopt(map)
        #expect(page.debugPlayer === player && player != nil, "a new player started the track again")
        #expect(page.playingURL == Self.url && page.debugPlayer?.volume == 0.7)
        #expect(map.debugPlayer == nil && map.playingURL == nil)
        page.stop()
    }

    /// The tap: the heard face's track is PARKED still playing, not stopped;
    /// the side taking the same track over gets that very player; another
    /// track's side gets nothing.
    @Test func theTapParksTheTrackAndTheSameTrackTakesIt() {
        FeedTrackHandoff.reset()
        let heard = HeardTrackPlayback(pool: nil, url: Self.url, rules: Self.rules())
        heard.start()
        heard.end(opened: true)
        #expect(FeedTrackHandoff.isParked(Self.url), "the open stopped the track")
        #expect(FeedTrackHandoff.take(url: Self.other) == nil, "another track took it")
        let parked = FeedTrackHandoff.take(url: Self.url)
        #expect(parked?.debugPlayer != nil && parked?.playingURL == Self.url)
        #expect(FeedTrackHandoff.take(url: Self.url) == nil, "taken twice")
        parked?.stop()
    }

    /// The way back: the page's track parked, the map's heard face adopts
    /// it — the same player, no new one from 0 — instead of starting anew.
    @Test func theWayBackAdoptsThePagesTrack() {
        FeedTrackHandoff.reset()
        let page = FeedSongPlayer()
        page.play(Self.url)
        let player = page.debugPlayer
        let carrier = FeedSongPlayer()
        carrier.adopt(page)
        FeedTrackHandoff.park(carrier)
        let heard = HeardTrackPlayback(pool: nil, url: Self.url, rules: Self.rules())
        heard.start()
        #expect(!FeedTrackHandoff.isParked(Self.url), "the heard face started its own track")
        #expect(heard.debugSong.debugPlayer === player, "the map's track started again from 0")
        #expect(heard.debugSong.debugPlayer?.volume == 1, "the track came back from silence")
        heard.end(opened: false)
    }

    /// Parking another track stops the one parked before; nothing is parked
    /// for a player that holds no track.
    @Test func aSecondParkStopsTheFirst() {
        FeedTrackHandoff.reset()
        let first = FeedSongPlayer()
        first.play(Self.url)
        FeedTrackHandoff.park(first)
        let second = FeedSongPlayer()
        second.play(Self.other)
        FeedTrackHandoff.park(second)
        #expect(first.playingURL == nil, "the first parked track plays on")
        #expect(FeedTrackHandoff.isParked(Self.other) && !FeedTrackHandoff.isParked(Self.url))
        FeedTrackHandoff.park(FeedSongPlayer())
        #expect(FeedTrackHandoff.isParked(Self.other), "an empty player displaced a track")
        FeedTrackHandoff.reset()
    }
}
