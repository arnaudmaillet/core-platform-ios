import Foundation
import Testing
@testable import Maps

/// **A ZOOM STEP OF 0.1 CHANGES FEW SLOTS** (#2627).
///
/// Measured on the three fixtures, ten steps each way from the fixture's
/// zoom, each pass fed the one before (as the map runs), over the markers on
/// screen at both zooms (`PlacementFixtures.churn`):
/// - a **slot change** is a marker that moved to another slot (more than
///   half its radius from where it was);
/// - the **churn** is every visible change: a slot change, a tier change, or
///   a marker shown or hidden.
///
/// The bounds, and why:
/// - **Slot changes ≤ `maxSlotChanges` (10 %) of the markers, every step.** A
///   marker that loses its place shrinks where it stands rather than jump
///   (`PlacementPass`), so slots stay put; the bound leaves the measured worst
///   step about half again of headroom.
/// - **Churn, averaged over the ten steps, ≤ `maxMeanChurnIn` (0.2) zooming
///   in and `maxMeanChurnOut` (0.35) zooming out.** A 0.1 step changes the
///   screen's area by 15 % (2^0.2): where the field is packed, about that
///   share of the markers MUST grow, shrink, show or hide, so ~13 % is the
///   floor either way. Zooming in, the pass sits near the floor; zooming out,
///   every touching pair overlaps at once (distances shrink 7 %), so about
///   twice the floor.
/// - **The hysteresis at least halves the churn** of placing from scratch.
struct PlacementChurnTests {
    static let maxSlotChanges = 0.10
    static let maxMeanChurnIn = 0.20
    static let maxMeanChurnOut = 0.35

    private static func steps(
        _ scene: PlacementFixtures.Scene, direction: Double, keepsLast: Bool
    ) -> [PlacementChurn] {
        let index = PlacementIndex(scene.candidates)
        var camera = scene.camera
        var last = PlacementEngine.layout(camera.snapshot(index))
        var measured: [PlacementChurn] = []
        for _ in 0..<10 {
            let next = camera.zoomed(by: 0.1 * direction)
            let layout = PlacementEngine.layout(next.snapshot(index, previous: keepsLast ? last : nil))
            // The markers on screen at both zooms: the zoomed-in screen.
            let inner = direction > 0 ? next.visible : camera.visible
            measured.append(PlacementFixtures.churn(from: last, to: layout, index: index, inner: inner))
            last = layout
            camera = next
        }
        return measured
    }

    private static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(max(values.count, 1))
    }

    @Test(arguments: PlacementFixtures.Scene.allCases)
    func aZoomStepOfATenthChangesFewSlots(scene: PlacementFixtures.Scene) {
        for direction in [1.0, -1.0] {
            let way = direction > 0 ? "in" : "out"
            let kept = Self.steps(scene, direction: direction, keepsLast: true)
            let fresh = Self.steps(scene, direction: direction, keepsLast: false)
            let slotChanges = kept.map { Double($0.jumped) / Double(max($0.counted, 1)) }
            let worstSlots = slotChanges.max() ?? 0
            let meanChurn = Self.mean(kept.map(\.share))
            let worstChurn = kept.map(\.share).max() ?? 0
            let freshMean = Self.mean(fresh.map(\.share))
            print(String(
                format: "[placement-churn] %@ %@: slot changes worst %.3f mean %.3f; churn mean %.3f worst %.3f;"
                    + " from scratch churn mean %.3f; on screen %ld–%ld",
                "\(scene)", way, worstSlots, Self.mean(slotChanges), meanChurn, worstChurn, freshMean,
                kept.map(\.counted).min() ?? 0, kept.map(\.counted).max() ?? 0
            ))
            #expect(worstSlots <= Self.maxSlotChanges, "\(scene) zooming \(way): slot changes \(worstSlots)")
            let bound = direction > 0 ? Self.maxMeanChurnIn : Self.maxMeanChurnOut
            #expect(meanChurn <= bound, "\(scene) zooming \(way): mean churn \(meanChurn)")
            #expect(meanChurn * 2 <= freshMean, "\(scene) zooming \(way): \(meanChurn) vs \(freshMean) from scratch")
            #expect(kept.allSatisfy { $0.counted > 0 }, "\(scene): no marker on screen to measure")
        }
    }
}
