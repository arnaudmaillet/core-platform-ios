import CoreGraphics
import Testing
@testable import Transitions

/// The three relations a flight's content declares (#2984), as poses at the
/// tile end (`tileShare` 1), halfway (½) and the page end (0): what is
/// visible, what fades, and — the owner's law of 2026-12-16 — never two runs
/// of words above zero alpha at the same time.
struct ZoomContentRelationTests {
    private let window = CGSize(width: 240, height: 300)

    private func pose(_ relation: ZoomContentRelation, _ tileShare: CGFloat) -> ZoomContentPose {
        ZoomContentPose(relation: relation, tileShare: tileShare, windowSize: window)
    }

    /// Whether `pose` shows its shared parts, its tile end and its page end
    /// at these alphas, to a hair.
    private func shows(_ pose: ZoomContentPose, shared: CGFloat, tile: CGFloat, page: CGFloat) -> Bool {
        abs(pose.shared - shared) < 1e-9 && abs(pose.tileEnd - tile) < 1e-9 && abs(pose.pageEnd - page) < 1e-9
    }

    // MARK: - Same layout: one view, only the cut fades

    /// A list row ↔ the text page: the words are ONE view the window crops,
    /// so they are whole at both ends and halfway; the row's "… Show more"
    /// is gone before the words it hid come in.
    @Test func aSameLayoutKeepsItsWordsAndFadesTheCutOutBeforeTheHiddenWordsIn() {
        #expect(shows(pose(.sameLayout, 1), shared: 1, tile: 1, page: 0))
        #expect(shows(pose(.sameLayout, 0.5), shared: 1, tile: 0, page: 0),
                "halfway the words are whole, and neither the cut nor the hidden words show")
        #expect(shows(pose(.sameLayout, 0), shared: 1, tile: 0, page: 1))
    }

    // MARK: - Different layout: fade through the ground

    /// A shelf card, a grid tile, the map tile: the departure's words go
    /// first, the window's ground and the anchors alone halfway, then the
    /// arrival's words. The anchors (the author's face and name) never fade.
    @Test func aDifferentLayoutFadesThroughTheGroundWithItsAnchorsKept() {
        #expect(shows(pose(.differentLayout, 1), shared: 1, tile: 1, page: 0))
        #expect(shows(pose(.differentLayout, 0.5), shared: 1, tile: 0, page: 0),
                "halfway is the ground and the anchors alone")
        #expect(shows(pose(.differentLayout, 0), shared: 1, tile: 0, page: 1))
    }

    /// The approved timings: out over the first 40 % of the flight, in over
    /// the last 40 %, read the same way from either end.
    @Test func eachEndFadesOverFortyPercentOfTheFlight() {
        #expect(pose(.differentLayout, 0.61).tileEnd > 0)
        #expect(pose(.differentLayout, 0.6).tileEnd < 1e-9)
        #expect(pose(.differentLayout, 0.4).pageEnd < 1e-9)
        #expect(pose(.differentLayout, 0.39).pageEnd > 0)
    }

    // MARK: - Different kind: the two-operand blend

    /// Text ↔ picture, or two pictures (#2987): the landing's operand opaque
    /// behind for the whole flight, only the page's moving over it — what
    /// departs fades over what it lands on.
    @Test func aDifferentKindKeepsTheLandingOpaqueAndFadesOnlyThePage() {
        #expect(shows(pose(.differentKind, 1), shared: 1, tile: 1, page: 0))
        #expect(shows(pose(.differentKind, 0.5), shared: 1, tile: 1, page: 0.5),
                "the operand behind must stay opaque: two transparent operands otherwise")
        #expect(shows(pose(.differentKind, 0), shared: 1, tile: 1, page: 1))
        for step in 0...100 {
            let current = pose(.differentKind, CGFloat(step) / 100)
            #expect(current.tileEnd == 1, "the landing behind moved at \(current.tileShare)")
        }
    }

    /// The flight places a picture's content; words place themselves, so the
    /// flight never resizes them (no layout pass during a flight).
    @Test func onlyAPicturesContentIsPlacedByTheFlight() {
        #expect(ZoomContentRelation.differentKind.flightPlacesContent)
        #expect(!ZoomContentRelation.sameLayout.flightPlacesContent)
        #expect(!ZoomContentRelation.differentLayout.flightPlacesContent)
    }

    // MARK: - The law, everywhere

    /// Swept across the whole flight: for the two relations whose ends are
    /// both words, never both ends above zero; the shared parts always whole.
    @Test func neverTwoRunsOfWordsAboveZeroAtOnce() {
        for relation in [ZoomContentRelation.sameLayout, .differentLayout] {
            for step in 0...1000 {
                let current = pose(relation, CGFloat(step) / 1000)
                #expect(!current.drawsBothEnds, "\(relation) drew both ends at \(current.tileShare)")
                #expect(current.shared == 1)
            }
        }
    }

    /// An animation is drawn as keyframes between sampled poses, and a
    /// keyframe interpolates LINEARLY between two neighbours: so no pair of
    /// neighbours may hold one end's words at one sample and the other's at
    /// the next, from any start — a caught flight starts mid-way.
    @Test func theSampledPathNeverInterpolatesTwoRunsOfWords() {
        let starts: [CGFloat] = [1, 0.93, 0.62, 0.5, 0.41, 0]
        for relation in [ZoomContentRelation.sameLayout, .differentLayout] {
            for from in starts {
                for to in starts where to != from {
                    let start = pose(relation, from)
                    var previous = start
                    for next in start.path(to: pose(relation, to)) {
                        #expect(!next.drawsBothEnds)
                        let mixes = (previous.tileEnd > 0 && next.pageEnd > 0)
                            || (previous.pageEnd > 0 && next.tileEnd > 0)
                        #expect(!mixes, "\(relation) \(from)→\(to) crossed at \(next.tileShare)")
                        previous = next
                    }
                    #expect(previous == pose(relation, to), "the path did not end on its target")
                }
            }
        }
    }

    /// The path carries the window's size with it, so a content scaled with
    /// the window (a different layout's words) rides the same curve.
    @Test func thePathInterpolatesTheWindowSize() {
        let tileWindow = CGSize(width: 100, height: 200)
        let start = ZoomContentPose(relation: .differentLayout, tileShare: 1, windowSize: tileWindow)
        let end = ZoomContentPose(relation: .differentLayout, tileShare: 0, windowSize: CGSize(width: 300, height: 600))
        let path = start.path(to: end)
        #expect(path.count >= 20, "a step wider than `pathStep`")
        for pose in path {
            let towardPage = 1 - pose.tileShare
            #expect(abs(pose.windowSize.width - (100 + 200 * towardPage)) < 1e-6)
            #expect(abs(pose.windowSize.height - (200 + 400 * towardPage)) < 1e-6)
        }
        #expect(path.last?.windowSize == end.windowSize)
    }
}
