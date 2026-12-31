import CoreLocation
import CoreModels
import QuartzCore
import Testing
import TestSupport
import UIKit
@testable import Maps

/// A viewful of posts arriving at once (#3238): the map zoomed right out, a
/// move brought about 60, and their cards were all built in the turn that
/// brought them. Counts only: the time a card takes is the test's own.
@MainActor
@Suite(.serialized)
struct MapArrivalsTests {
    private static let home = CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522)

    /// 60 posts just arrived, no frame drawn yet; each card costs `card`.
    private func arrived(card: CFTimeInterval = 0.002) throws -> MapLoadRig {
        let rig = try MapLoadRig(
            posts: MapLoadRig.field("home", around: Self.home, zoom: 13, rows: 10, columns: 6, spacing: 60),
            centre: Self.home, zoom: 13
        )
        var time = 0.0
        rig.store.clock = {
            defer { time += card }
            return time
        }
        rig.look(at: Self.home, zoom: 13)
        try #require(rig.ids.count == 60)
        return rig
    }

    private func built(_ rig: MapLoadRig) -> Set<String> {
        Set(rig.ids.filter { rig.store.entry($0)?.builtView != nil })
    }

    private func distance(_ id: String, in rig: MapLoadRig) throws -> Double {
        let point = MapPoint(try #require(rig.store.entry(id)).marker.coordinate), centre = MapPoint(rig.centre)
        return hypot(point.x - centre.x, point.y - centre.y)
    }

    // MARK: - A few per frame

    @Test func theTurnThatBringsThePostsBuildsNoCard() throws {
        let rig = try arrived()
        #expect(built(rig).isEmpty)
        #expect(rig.store.markers.count == 60, "the screen must know them at once")
    }

    /// Two cards of 2 ms fill a frame's 3 ms: never a third, and never none.
    @Test func eachFrameBuildsWhatItsTimeAllows() throws {
        let rig = try arrived()
        for frame in 1...30 {
            rig.store.step(at: CACurrentMediaTime())
            #expect(built(rig).count == 2 * frame)
        }
        #expect(rig.store.arrivals.isEmpty)
        let slow = try arrived(card: 0.02)
        for frame in 1...5 {
            slow.store.step(at: CACurrentMediaTime())
            #expect(built(slow).count == frame, "a card longer than the frame's time is built all the same")
        }
    }

    @Test func theNearestTheMiddleComeFirst() throws {
        let rig = try arrived()
        for _ in 0..<5 { rig.store.step(at: CACurrentMediaTime()) }
        let first = built(rig)
        let farthest = try first.map { try distance($0, in: rig) }.max() ?? 0
        let nearestLeft = try rig.ids.filter { !first.contains($0) }.map { try distance($0, in: rig) }.min() ?? 0
        #expect(first.count == 10)
        #expect(farthest <= nearestLeft * 1.000_001)
    }

    /// Across the antimeridian, the near one is the one on its other side.
    @Test func theNearestIsTheShortWayRoundTheGlobe() {
        var arrivals = MapMarkerArrivals()
        arrivals.add("far", at: MapPoint(CLLocationCoordinate2D(latitude: 0, longitude: 120)))
        arrivals.add("across", at: MapPoint(CLLocationCoordinate2D(latitude: 0, longitude: -179)))
        #expect(arrivals.next(near: MapPoint(CLLocationCoordinate2D(latitude: 0, longitude: 179))) == "across")
        #expect(arrivals.next(near: nil) == "far")
        #expect(arrivals.next(near: nil) == nil)
    }

    /// A tap, a hero or a close onto a post reads its card: it is there,
    /// built and dressed, before its turn — and once.
    @Test func aCardAskedForBeforeItsTurnIsBuiltAtOnce() throws {
        let rig = try arrived()
        let last = try #require(rig.ids.max { (try? distance($0, in: rig)) ?? 0 < (try? distance($1, in: rig)) ?? 0 })
        let entry = try #require(rig.store.entry(last))
        let view = try #require(entry.view as? MapMarkerView)
        #expect(view.representedPin == (entry.marker as? MapAnnotation)?.pin)
        #expect(built(rig) == [last] && rig.store.arrivals.count == 59)
        for _ in 0..<40 { rig.store.step(at: CACurrentMediaTime()) }
        #expect(entry.view === view)
        #expect(built(rig).count == 60)
    }

    /// Every post ends drawn, and a still map's loop ends.
    @Test func everyPostEndsOnTheMap() async throws {
        let rig = try arrived()
        #expect(await rig.rest(), "the map never came to rest")
        #expect(rig.store.drawnCount == 60)
        // Built one after the other, they hold what they held built at once
        // (#3166): whole pictures for the faces drawn and the spares alone.
        let whole = rig.scene.pictures.filter { if case .cover = $0.value.content { true } else { false } }.keys
        let mayHold = rig.store.pictures.drawn.union(rig.store.pictures.spares)
        #expect(!whole.isEmpty && Set(whole).isSubset(of: mayHold))
    }

    // MARK: - What leaves takes everything with it

    /// The screen hands every displayed post its words and its author's mark,
    /// drawn or not; the ones that left before they were drawn kept them for
    /// as long as the app ran: 272 tiles and 376 marks for 63 posts.
    @Test func aPostThatLeavesBeforeItIsDrawnLeavesNothing() async throws {
        let rig = try arrived()
        let empty = try MapLoadRig(posts: [], centre: Self.home, zoom: 13).heldCounts
        rig.scene.heardWidth = 430
        for id in rig.ids {
            rig.scene.setTextTile(MapTextTileSource(text: "Up on the ridge"), for: id)
            rig.scene.setAuthorMark(MapFaceAuthorMark(key: "author:ana"), picture: nil, for: id)
        }
        // Some built, none drawn; the others not even built.
        rig.store.step(at: CACurrentMediaTime())
        #expect(rig.store.drawnCount == 0 && !built(rig).isEmpty)
        #expect((rig.heldCounts["faces.textTiles"] ?? 0) == 120)
        rig.look(at: CLLocationCoordinate2D(latitude: -30, longitude: -150), zoom: 13)
        #expect(rig.ids.isEmpty)
        #expect(await rig.rest(), "the empty map never came to rest")
        #expect(MapHeldObjectsTests.changes(empty, rig.heldCounts) == [])
    }

    /// Its view goes a few frames later, whatever comes meanwhile: views never
    /// pile up while the map moves on.
    @Test func theViewsOfThePostsThatLeftNeverPileUp() throws {
        let rig = try MapLoadRig(
            posts: MapLoadRig.field("home", around: Self.home, zoom: 13, rows: 10, columns: 6, spacing: 60),
            centre: Self.home, zoom: 13
        )
        weak var gone: UIView?
        var most = 0
        for move in 0..<100 {
            rig.look(at: Self.home, zoom: 13)
            rig.store.step(at: CACurrentMediaTime())
            if move == 0 { gone = rig.ids.first.flatMap(rig.store.entry)?.builtView }
            #expect(move > 0 || gone != nil)
            rig.look(at: CLLocationCoordinate2D(latitude: -30, longitude: -150), zoom: 13)
            rig.store.step(at: CACurrentMediaTime())
            most = max(most, rig.store.heldCounts["markers.leaving"] ?? 0)
        }
        // 60 come and go every two frames: a tenth a frame holds five moves'.
        #expect(most > 0 && most <= 360, "\(most) views held")
        for _ in 0..<40 { rig.store.step(at: CACurrentMediaTime()) }
        #expect(rig.store.heldCounts["markers.leaving"] == 0 && gone == nil)
    }

    // MARK: - Only what changed

    /// The server's next answer holds the same posts: nothing is drawn again.
    /// One of them changed: it alone is.
    @Test func aPostThatDidNotChangeIsNotDrawnAgain() async throws {
        let rig = try arrived()
        #expect(await rig.rest())
        let versions = rig.scene.pictureVersions
        #expect(versions.count == 60)
        for marker in rig.store.markers { rig.store.refresh(marker) }
        for _ in 0..<30 { rig.store.step(at: CACurrentMediaTime()) }
        #expect(rig.scene.pictureVersions == versions)

        let id = try #require(rig.ids.first), entry = try #require(rig.store.entry(id))
        let marker = try #require(entry.marker as? MapAnnotation), pin = marker.pin
        marker.update(pin: MapPin(
            postID: pin.postID, latitude: pin.latitude, longitude: pin.longitude, thumbnailURL: pin.thumbnailURL,
            kind: pin.kind, likeCount: pin.likeCount + 5_000
        ))
        for marker in rig.store.markers { rig.store.refresh(marker) }
        for _ in 0..<30 { rig.store.step(at: CACurrentMediaTime()) }
        let drawnAgain = rig.scene.pictureVersions.filter { $0.value != versions[$0.key] }.keys
        #expect(Array(drawnAgain) == [id])
    }

    /// A voice's panel is drawn for the face about to show it, never for the
    /// words handed over again at each batch: 7.9 s of the main thread in a
    /// minute.
    @Test func aVoicePanelIsDrawnOnlyWithItsTile() async throws {
        let rig = try arrived()
        #expect(await rig.rest())
        let voice = PostVoice(assetID: "hike", url: nil, duration: 12, waveform: Array(repeating: 14, count: 100))
        var panels = 0
        rig.scene.heardWidth = 430
        rig.scene.drawVoicePanel = { _ in
            panels += 1
            return nil
        }
        for _ in 0..<5 {
            for id in rig.ids { rig.scene.setTextTile(MapTextTileSource(text: "Ridge", voice: voice), for: id) }
        }
        #expect(panels == 0)
        rig.scene.prepareTextTile(try #require(rig.ids.first))
        #expect(panels == 1)
    }
}
