import CoreModels
import Foundation
import MapKit
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Maps
@testable import MediaUI

/// The calm map, the map's motion (#2599; #2610): no marker moves — no
/// preview sheet advances and no icon animates, at rest or while the map
/// moves, the featured marker's included. Only the featured post's preview
/// moves (`MapFeaturedPostTests`).
///
/// This target never stands up an `MKMapView`: the markers are real marker
/// views, made the way the map screen makes them.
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

    typealias Marker = (annotation: any MKAnnotation, view: any MapMotionMarker)

    /// A media marker wearing its preview sheet, at its own phase.
    private func mediaMarker(_ id: String, phase: Int = 0) -> Marker {
        let annotation = MapAnnotation(pin: pin(id))
        let view = MapAnnotationView(annotation: annotation, reuseIdentifier: nil)
        view.configure(with: annotation.pin, imagePipeline: pipeline)
        view.card.setPreviewSheet((art(), phase))
        return (annotation, view)
    }

    /// A text marker wearing its animated icon.
    private func iconMarker(_ id: String, phase: Int = 3) -> Marker {
        let annotation = MapAnnotation(pin: pin(id, kind: .text, icon: "icon-\(id)"))
        let view = MapAnnotationView(annotation: annotation, reuseIdentifier: nil)
        view.configure(with: annotation.pin, imagePipeline: pipeline)
        view.applyIconArt((art(), phase))
        return (annotation, view)
    }

    /// A group led by a video post, wearing its preview sheet.
    private func groupMarker(_ id: String, phase: Int = 2) -> Marker {
        let group = MapComputedCluster(MapClusterEngine.Item(
            representative: pin(id), memberIDs: [PostID(id), PostID("other")],
            latitude: 48.85, longitude: 2.35, place: nil
        ))
        let view = MapClusterAnnotationView(annotation: group, reuseIdentifier: nil)
        view.configure(with: group, imagePipeline: pipeline)
        view.card.setPreviewSheet((art(), phase))
        return (group, view)
    }

    private func preview(of marker: Marker) throws -> AnimatedIconView {
        try #require(marker.view.card.debugPreviewSheetFace as? AnimatedIconView)
    }

    private func icon(of marker: Marker) throws -> AnimatedIconView {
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

    // MARK: - No marker moves

    /// At rest, every marker stands still: ten media markers, a group and the
    /// featured text marker — the one nearest the centre included. The HUD's
    /// `playing=` and `icons_playing=` read 0.
    @Test func atRestNoMarkerAdvances() throws {
        try underPolicy { () throws in
            let media = (0..<10).map { mediaMarker("m\($0)", phase: $0) }
            let group = groupMarker("g")
            let featured = iconMarker("t0")
            (featured.view as? MapAnnotationView)?.setFeatured(true, animated: false)
            for marker in media + [group] {
                #expect(try !preview(of: marker).isAnimating, "a preview sheet advances on the calm map")
            }
            #expect(try !icon(of: featured).isAnimating, "the featured marker's icon moves")
        }
    }

    /// A recycled marker stays still: the stilling is the view's, made once.
    @Test func aRecycledMarkerStaysStill() throws {
        try underPolicy { () throws in
            let marker = mediaMarker("a", phase: 4)
            (marker.view as? MKAnnotationView)?.prepareForReuse()
            (marker.view as? MapAnnotationView)?.configure(with: pin("b"), imagePipeline: pipeline)
            marker.view.card.setPreviewSheet((art(), 2))
            #expect(try !preview(of: marker).isAnimating, "a recycled marker plays its sheet")
            #expect(marker.view.card.holdsPreview && marker.view.card.holdsIcon)
        }
    }

    // MARK: - The still

    /// A still marker shows its own frame — its phase's — as Reduce Motion
    /// does: no field of identical frames.
    @Test func aStillMarkerShowsItsPhasesFrame() throws {
        try underPolicy { () throws in
            let first = mediaMarker("a", phase: 5), second = mediaMarker("b", phase: 1)
            let (firstSheet, secondSheet) = (try preview(of: first), try preview(of: second))
            #expect(firstSheet.isPaused && firstSheet.displayedFrame == 5)
            #expect(secondSheet.isPaused && secondSheet.displayedFrame == 1)
        }
    }

    /// A transition off a still marker takes off on the frame it shows, held:
    /// a still flies as a still.
    @Test func aTransitionCardTakesTheMarkersHeldFrame() throws {
        try underPolicy { () throws in
            let marker = mediaMarker("a", phase: 6)
            let shown = try #require(marker.view.card.shownPreview)
            let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
            card.setFace(.media)
            card.wearHolds((icon: marker.view.card.holdsIcon, preview: marker.view.card.holdsPreview))
            card.setPreviewSheet(shown)
            let flown = try #require(card.debugPreviewSheetFace as? AnimatedIconView)
            #expect(flown.isPaused && !flown.isAnimating, "the card plays a marker that stands still")
            let shownFrame = try preview(of: marker).displayedFrame
            #expect(flown.displayedFrame == shownFrame, "the card took off on another frame")
        }
    }

    // MARK: - The pick

    /// The featured post's pick: its 18 pt give and its 0.15 s after the rest.
    @Test func thePickKeepsItsGiveAndMoment() {
        #expect(MapCentrePick.give == 18)
        #expect(MapCentrePick.settleDelay == 0.15)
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

    // MARK: - Unchanged

    /// Reduce Motion: nothing advances, as before.
    @Test func reduceMotionStillsEverything() throws {
        try underPolicy(.still) { () throws in
            let media = (0..<4).map { mediaMarker("m\($0)", phase: $0) }
            let featured = iconMarker("t0")
            for marker in media { #expect(try !preview(of: marker).isAnimating, "a preview advanced under Reduce Motion") }
            #expect(try !icon(of: featured).isAnimating, "an icon moved under Reduce Motion")
        }
    }
}
