import CoreModels
import EmoteKit
import Foundation
import MapKit
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps
@testable import MediaUI

/// The calm map, the map's motion (#2599): at rest only the media marker
/// nearest the centre plays and only the featured icon moves; while the map
/// moves, and before the first pick, nothing does.
///
/// This target never stands up an `MKMapView`: the markers are real marker
/// views, handed to `MapCalmMotion` the way the map screen hands them over.
///
/// ⚠️ THE MOTION POLICY IS FORCED (`AnimatedIconView.forcedPolicy`) so the
/// test host's idle calm or Low Power cannot still the previews, and the
/// media clock is held (`AnimatedIconView.mediaTime`) so a frame read twice
/// is the same frame. Both are process-wide: each test sets, asserts and
/// puts them back SYNCHRONOUSLY, with no `await` between.
@MainActor
struct MapCalmMotionTests {
    // MARK: - Fixtures

    /// `frames` cells of 0.1 s: art that moves when it may.
    private func art(frames: Int = 8) -> AnimatedIconArt {
        let image = UIGraphicsImageRenderer(
            size: CGSize(width: 8 * frames, height: 8),
            format: { let format = UIGraphicsImageRendererFormat(); format.scale = 1; return format }()
        ).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8 * frames, height: 8))
        }
        return .sheet(AnimatedIconSheet(sheet: image, frameCount: frames, columns: frames, frameDuration: 0.1))
    }

    private func pin(_ id: String, kind: MapPin.Kind = .video, icon: String? = nil) -> MapPin {
        MapPin(
            postID: PostID(id), latitude: 48.85, longitude: 2.35,
            thumbnailURL: kind == .text ? nil : URL(string: "mock://media/\(id)"), kind: kind,
            animatedIconID: icon, previewSheetID: kind == .video ? "sheet-\(id)" : nil
        )
    }

    private let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher())

    /// A media marker wearing its preview sheet, at its own phase.
    private func mediaMarker(_ id: String, phase: Int = 0) -> MapCalmMotion.Marker {
        let annotation = MapAnnotation(pin: pin(id))
        let view = MapAnnotationView(annotation: annotation, reuseIdentifier: nil)
        view.configure(with: annotation.pin, imagePipeline: pipeline)
        view.card.setPreviewSheet((art(), phase))
        return (annotation, view)
    }

    /// A text marker wearing its animated icon.
    private func iconMarker(_ id: String, phase: Int = 3) -> MapCalmMotion.Marker {
        let annotation = MapAnnotation(pin: pin(id, kind: .text, icon: "icon-\(id)"))
        let view = MapAnnotationView(annotation: annotation, reuseIdentifier: nil)
        view.configure(with: annotation.pin, imagePipeline: pipeline)
        view.applyIconArt((art(), phase))
        return (annotation, view)
    }

    private func preview(of marker: MapCalmMotion.Marker) throws -> AnimatedIconView {
        try #require(marker.view.card.debugPreviewSheetFace as? AnimatedIconView)
    }

    private func icon(of marker: MapCalmMotion.Marker) throws -> AnimatedIconView {
        try #require(marker.view.card.debugIconFace as? AnimatedIconView)
    }

    /// Runs `body` with the previews' policy forced to `policy` and the media
    /// clock held, and puts both back — synchronously.
    private func underPolicy(_ policy: AnimatedIconView.MotionPolicy = .full, _ body: () throws -> Void) rethrows {
        let forced = AnimatedIconView.forcedPolicy
        let clock = AnimatedIconView.mediaTime
        let instant = CACurrentMediaTime()
        AnimatedIconView.forcedPolicy = policy
        AnimatedIconView.mediaTime = { instant }
        defer {
            AnimatedIconView.forcedPolicy = forced
            AnimatedIconView.mediaTime = clock
        }
        try body()
    }

    /// Ten media markers, the third nearest the centre.
    private func field() -> (markers: [MapCalmMotion.Marker], points: [CGPoint]) {
        let markers = (0..<10).map { mediaMarker("m\($0)", phase: $0) }
        let points = (0..<10).map { index in
            index == 2 ? CGPoint(x: 205, y: 300) : CGPoint(x: 40 + 36 * CGFloat(index), y: 120 + 60 * CGFloat(index % 3))
        }
        return (markers, points)
    }

    private static let centre = CGPoint(x: 200, y: 300)

    private func candidates(
        _ markers: [MapCalmMotion.Marker], at points: [CGPoint]
    ) -> [(annotation: any MKAnnotation, point: CGPoint)] {
        zip(markers, points).map { ($0.annotation, $1) }
    }

    // MARK: - Before the first pick

    /// Markers that arrive before the first pick — the map's first markers —
    /// hold: nothing plays until the map has rested a moment, then one does.
    @Test func beforeTheFirstPickEveryMarkerHolds() throws {
        try underPolicy { () throws in
            let (media, points) = field()
            let featured = iconMarker("t0")
            let markers = media + [featured]
            let calm = MapCalmMotion()
            calm.apply(to: markers, featured: featured.annotation)
            #expect(!calm.hasPicked && calm.playing == nil)
            for marker in media { #expect(try !preview(of: marker).isAnimating, "a preview played before the first pick") }
            #expect(try !icon(of: featured).isAnimating, "the featured icon moved before the first pick")
            calm.rest(candidates: candidates(media, at: points), centre: Self.centre, markers: markers, featured: featured.annotation)
            #expect(try media.filter { try preview(of: $0).isAnimating }.count == 1, "the first pick did not let one play")
        }
    }

    // MARK: - At rest, one media marker

    /// Flag on, at rest: exactly one of ten media markers advances, the one
    /// nearest the centre; the others hold.
    @Test func atRestOnlyTheMediaMarkerNearestTheCentrePlays() throws {
        try underPolicy { () throws in
            let (markers, points) = field()
            let calm = MapCalmMotion()
            calm.mapWillMove(markers)
            calm.rest(candidates: candidates(markers, at: points), centre: Self.centre, markers: markers, featured: nil)
            let advancing = try markers.filter { try preview(of: $0).isAnimating }
            #expect(advancing.count == 1, "\(advancing.count) previews advance at rest")
            #expect(advancing.first.map { $0.annotation === markers[2].annotation } == true, "not the one nearest the centre")
            #expect(MapsViewController.same(calm.playing, markers[2].annotation))
        }
    }

    /// Flag on, while the map moves — a pan, a pinch, the deceleration, a
    /// zoom flight all start with `mapWillMove` — nothing advances, the
    /// playing marker included; and nothing plays before the pick.
    @Test func whileTheMapMovesNothingAdvances() throws {
        try underPolicy { () throws in
            let (media, points) = field()
            let featured = iconMarker("t0")
            let markers = media + [featured]
            let calm = MapCalmMotion()
            calm.rest(candidates: candidates(media, at: points), centre: Self.centre, markers: markers, featured: featured.annotation)
            #expect(try preview(of: media[2]).isAnimating)
            calm.mapWillMove(markers)
            for marker in media { #expect(try !preview(of: marker).isAnimating, "a preview advanced while the map moved") }
            #expect(try !icon(of: featured).isAnimating, "the featured icon moved while the map did")
            // Markers arriving before the pick hold too.
            let arriving = mediaMarker("late")
            calm.apply(to: [arriving], featured: nil)
            #expect(try !preview(of: arriving).isAnimating, "a marker arriving mid-move played")
        }
    }

    /// The pick is the text bubble's: the same rule, its 18 pt give and its
    /// 0.15 s after the rest. A small pan that keeps the playing marker
    /// within the give does not change it; a nearer one past the give does.
    @Test func thePickIsTheTextBubblesWithItsGiveAndMoment() throws {
        #expect(MapCentrePick.give == 18)
        #expect(MapCentrePick.settleDelay == 0.15)
        #expect(MapsViewController.textBubbleGive == MapCentrePick.give)
        #expect(MapsViewController.textBubbleSettleDelay == MapCentrePick.settleDelay)
        try underPolicy { () throws in
            let a = mediaMarker("a"), b = mediaMarker("b")
            let calm = MapCalmMotion()
            let markers = [a, b]
            calm.rest(candidates: candidates(markers, at: [CGPoint(x: 200, y: 330), CGPoint(x: 200, y: 360)]),
                      centre: Self.centre, markers: markers, featured: nil)
            #expect(MapsViewController.same(calm.playing, a.annotation))
            // b is now 10 pt nearer than a: within the give, a keeps playing.
            calm.mapWillMove(markers)
            calm.rest(candidates: candidates(markers, at: [CGPoint(x: 200, y: 330), CGPoint(x: 200, y: 320)]),
                      centre: Self.centre, markers: markers, featured: nil)
            #expect(MapsViewController.same(calm.playing, a.annotation), "a small pan changed the playing marker")
            let (aSheet, bSheet) = (try preview(of: a), try preview(of: b))
            #expect(aSheet.isAnimating && !bSheet.isAnimating)
            // b is now 25 pt nearer: past the give, b plays.
            calm.mapWillMove(markers)
            calm.rest(candidates: candidates(markers, at: [CGPoint(x: 200, y: 330), CGPoint(x: 200, y: 305)]),
                      centre: Self.centre, markers: markers, featured: nil)
            #expect(MapsViewController.same(calm.playing, b.annotation))
            #expect(!aSheet.isAnimating && bSheet.isAnimating)
        }
    }

    /// The pick waits for the rest: it runs 0.15 s after it is scheduled,
    /// once; a move first drops it, and a later rest starts the wait over.
    @Test func thePickRunsAMomentAfterTheRestUnlessTheMapMovesFirst() {
        var waiting: [(delay: TimeInterval, work: DispatchWorkItem)] = []
        let pick = MapRestPick { delay, work in waiting.append((delay, work)) }
        var runs = 0
        pick.schedule { runs += 1 }
        #expect(waiting.map(\.delay) == [0.15])
        #expect(runs == 0 && pick.isPending, "the pick ran before the moment after the rest")
        pick.cancel()
        waiting[0].work.perform()
        #expect(runs == 0, "a move did not drop the pick")
        pick.schedule { runs += 1 }
        pick.schedule { runs += 10 }
        waiting[1].work.perform()
        #expect(runs == 0, "a rest scheduled again did not start the wait over")
        waiting[2].work.perform()
        #expect(runs == 10 && !pick.isPending)
    }

    // MARK: - No jump

    /// A stop and a start show no jump: the stopped marker keeps the frame it
    /// was on, and plays on from it.
    @Test func aStopAndAStartKeepTheDisplayedFrame() throws {
        try underPolicy { () throws in
            let a = mediaMarker("a", phase: 5), b = mediaMarker("b", phase: 1)
            let markers = [a, b]
            let calm = MapCalmMotion()
            calm.rest(candidates: candidates(markers, at: [CGPoint(x: 200, y: 310), CGPoint(x: 40, y: 80)]),
                      centre: Self.centre, markers: markers, featured: nil)
            let playing = try preview(of: a)
            let before = try #require(playing.displayedFrame)
            calm.mapWillMove(markers)
            #expect(playing.isPaused && playing.displayedFrame == before, "the stop jumped from frame \(before)")
            calm.rest(candidates: candidates(markers, at: [CGPoint(x: 200, y: 310), CGPoint(x: 40, y: 80)]),
                      centre: Self.centre, markers: markers, featured: nil)
            #expect(playing.isAnimating && playing.displayedFrame == before, "the start jumped from frame \(before)")
            // A marker dressed while held, never played, shows its own still
            // (its phase's frame), as Reduce Motion does.
            let fresh = PinCardView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
            fresh.setFace(.media)
            fresh.holdsPreview = true
            fresh.setPreviewSheet((art(), 3))
            let still = try #require(fresh.debugPreviewSheetFace as? AnimatedIconView)
            #expect(still.isPaused && still.displayedFrame == 3)
        }
    }

    /// A transition off a held marker takes off on the frame it shows, held:
    /// a still flies as a still.
    @Test func aTransitionCardTakesTheMarkersHeldFrame() throws {
        try underPolicy { () throws in
            let a = mediaMarker("a", phase: 6)
            let calm = MapCalmMotion()
            calm.mapWillMove([a])
            let shown = try #require(a.view.card.shownPreview)
            let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
            card.setFace(.media)
            card.wearHolds((icon: a.view.card.holdsIcon, preview: a.view.card.holdsPreview))
            card.setPreviewSheet(shown)
            let flown = try #require(card.debugPreviewSheetFace as? AnimatedIconView)
            #expect(flown.isPaused && !flown.isAnimating, "the card plays a marker that stands still")
            let marker = try preview(of: a).displayedFrame
            #expect(flown.displayedFrame == marker, "the card took off on another frame")
        }
    }

    // MARK: - Icons (the owner's choice 1: the same rule)

    /// At rest only the featured text marker's icon moves; the others stand
    /// in their resting pose — not mid-motion. While the map moves, none does.
    @Test func onlyTheFeaturedIconMovesAndOnlyAtRest() throws {
        try underPolicy { () throws in
            let featured = iconMarker("t0", phase: 3), other = iconMarker("t1", phase: 5)
            let markers = [featured, other]
            let calm = MapCalmMotion()
            calm.mapWillMove(markers)
            #expect(try !icon(of: featured).isAnimating)
            #expect(try !icon(of: other).isAnimating)
            calm.rest(candidates: [], centre: Self.centre, markers: markers, featured: featured.annotation)
            #expect(try !icon(of: other).isAnimating, "an icon that is not featured moves")
            #expect(try icon(of: other).displayedFrame == 5, "the still icon is not in its resting pose")
            #expect(featured.view.card.holdsIcon == false && other.view.card.holdsIcon == true)
            if EmoteMapIcons.playbackPolicy == .full {
                #expect(try icon(of: featured).isAnimating, "the featured icon stands still at rest")
            }
            calm.mapWillMove(markers)
            #expect(try !icon(of: featured).isAnimating, "the featured icon moved while the map did")
        }
    }

    // MARK: - Unchanged

    /// Reduce Motion: nothing advances, the marker nearest the centre and the
    /// featured icon included.
    @Test func reduceMotionStillsEverything() throws {
        try underPolicy(.still) { () throws in
            let (media, points) = field()
            let featured = iconMarker("t0")
            let markers = media + [featured]
            let calm = MapCalmMotion()
            calm.rest(candidates: candidates(media, at: points), centre: Self.centre, markers: markers, featured: featured.annotation)
            #expect(MapsViewController.same(calm.playing, media[2].annotation))
            for marker in media { #expect(try !preview(of: marker).isAnimating, "a preview advanced under Reduce Motion") }
            #expect(try !icon(of: featured).isAnimating, "an icon moved under Reduce Motion")
        }
    }

    /// A group counts as one marker, by the face it shows: a group led by a
    /// video post plays like a lone one; a text-led group or a photo never
    /// takes the pick.
    @Test func aGroupCountsAsOneMarkerByItsFace() {
        func group(_ representative: MapPin) -> MapComputedCluster {
            MapComputedCluster(MapClusterEngine.Item(
                representative: representative, memberIDs: [representative.postID, PostID("other")],
                latitude: 48.85, longitude: 2.35, place: nil
            ))
        }
        #expect(MapCalmMotion.previewPin(of: group(pin("v")))?.postID == PostID("v"))
        #expect(MapCalmMotion.previewPin(of: group(pin("t", kind: .text))) == nil)
        #expect(MapCalmMotion.previewPin(of: MapAnnotation(pin: pin("p", kind: .photo))) == nil)
        #expect(MapCalmMotion.previewPin(of: MapAnnotation(pin: pin("v"))) != nil)
    }
}

