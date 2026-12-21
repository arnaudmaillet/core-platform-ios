import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The edge zoom about the heard face (#3066, the owner's device check
/// 2026-12-21: « s'il y a une annotation regardée, zoomer sur sa zone »):
/// its true point, read once at the grab, the anchor of every frame in and
/// out; the face stays heard; none heard, the visible centre.
@MainActor
struct MapEdgeZoomHeardAnchorTests {
    /// ⚠️ The controller holds its host weakly: keep both to the end.
    private func controller(zoom: Double, heard: CGPoint?) -> (MapEdgeZoomController, EdgeZoomHostStandIn) {
        let host = EdgeZoomHostStandIn(zoom: zoom)
        host.heardAnchor = heard
        let suite = "MapEdgeZoomHeardAnchorTests-\(UUID().uuidString)"
        let controller = MapEdgeZoomController(
            reducesMotion: { true }, hintDefaults: UserDefaults(suiteName: suite) ?? .standard
        )
        controller.host = host
        controller.ruler.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        controller.ruler.layoutIfNeeded()
        return (controller, host)
    }

    /// With a face heard, the edge zoom in and out zooms about its point,
    /// every frame — the point read at the grab, not again: the face stays
    /// fixed on the screen while the map grows and shrinks round it.
    @Test func withAHeardFaceTheEdgeZoomKeepsItFixed() {
        let face = CGPoint(x: 180, y: 410)
        let (controller, host) = controller(zoom: 12, heard: face)
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 500, time: 0)
            #expect(host.willMoveAnchors == [.heard(face)])
            host.heardAnchor = CGPoint(x: 10, y: 10)
            controller.move(toY: 420, time: 0.1)
            #expect(host.zoom == 14, "up 80 pt: two levels in")
            controller.move(toY: 580, time: 0.3)
            #expect(host.zoom == 10, "down: out")
            #expect(!host.anchors.isEmpty && host.anchors.allSatisfy { $0 == face }, "about the face, every frame")
            controller.release(time: 0.8)
            #expect(host.anchors.allSatisfy { $0 == face } && host.didRest == 1)
        }
    }

    /// The zoom about the heard face never frees the map: the face stays
    /// heard through it. The quick zoom's does, as a pinch.
    @Test func theHeardFacesZoomKeepsItHeard() {
        #expect(!MapEdgeZoomAnchor.heard(.zero).freesTheMap)
        #expect(MapEdgeZoomAnchor.tap(.zero).freesTheMap)
        #expect(MapEdgeZoomAnchor.heard(CGPoint(x: 3, y: 4)).point == CGPoint(x: 3, y: 4))
    }

    /// With no face heard, the edge zoom keeps the visible centre (no
    /// anchor), and frees the map as before.
    @Test func withNoHeardFaceTheEdgeZoomKeepsTheVisibleCentre() {
        let (controller, host) = controller(zoom: 12, heard: nil)
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 500, time: 0)
            controller.move(toY: 460, time: 0.1)
            controller.release(time: 0.5)
            #expect(host.willMoveAnchors == [nil])
            #expect(!host.anchors.isEmpty && host.anchors.allSatisfy { $0 == nil })
        }
    }

    /// The quick zoom keeps its tap's point, a face heard or not; VoiceOver's
    /// step keeps the visible centre.
    @Test func theQuickZoomKeepsItsTapAndVoiceOverTheCentre() {
        let tap = CGPoint(x: 90, y: 300)
        let (controller, host) = controller(zoom: 12, heard: CGPoint(x: 180, y: 410))
        withExtendedLifetime((controller, host)) {
            controller.begin(atY: 500, time: 0, about: tap)
            controller.move(toY: 460, time: 0.1)
            controller.release(time: 0.5)
            #expect(host.willMoveAnchors == [.tap(tap)])
            #expect(host.anchors.allSatisfy { $0 == tap })
            controller.step(levels: 1)
            #expect(host.anchors.last == .some(nil), "VoiceOver: the visible centre")
        }
    }
}
