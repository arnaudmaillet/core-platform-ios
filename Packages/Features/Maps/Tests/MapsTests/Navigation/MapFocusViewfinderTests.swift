import CoreGraphics
import Testing
@testable import Maps

/// The viewfinder (#3067, the owner's device check 2026-12-21): a post is
/// heard only when its face, at its plain size, overlaps the reticle's ring
/// — round, media and text faces alike — the heard one kept within a margin.
struct MapFocusViewfinderTests {
    private static let spot = CGPoint(x: 200, y: 300)
    private static let ring = MapFocusViewfinder.ring
    private static let config = PlacementConfig.map

    /// A face of `shape` laid at `tier`, its centre `dx`, `dy` from the spot.
    private static func face(
        _ id: String, _ shape: PlacementShape, tier: PlacementTier = .large, dx: CGFloat, dy: CGFloat = 0
    ) -> MapFocusPick.Candidate {
        MapFocusPick.Candidate(
            id: id, centre: CGPoint(x: spot.x + dx, y: spot.y + dy),
            outline: .plain(shape: shape, tier: tier, diameter: nil, config: config)
        )
    }

    private static func heard(_ candidates: [MapFocusPick.Candidate], keeping current: String? = nil) -> String? {
        MapFocusPick.inViewfinder(ring, spot: spot, among: candidates, keeping: current)
    }

    private static let media = MapFaceShape.square.outline
    /// A text post: its bubble's circle, its tile only at the heard size.
    private static let text: PlacementShape = {
        var shape = PlacementShape.circle
        shape.tile = PlacementShape.Tile(aspect: 1.6, side: 140, corner: 0.3)
        return shape
    }()

    /// The ring is 18 pt across: a face's outline reaches it from 9 pt.
    @Test func theRingsReachIsItsRadius() {
        #expect(Self.ring.reach == 9)
        #expect(MapFocusViewfinder.dot.reach == -2, "the dot: covered whole")
        #expect(Self.ring.keepMargin > 0 && Self.ring.switchMargin == MapFreeNav.correctionMargin)
    }

    /// A round face 48 pt across: heard while its outline touches the ring,
    /// never once it doesn't.
    @Test func aRoundFaceIsHeardOnlyWhileItsOutlineTouchesTheRing() {
        let radius = CGFloat(Self.config.largeDiameter / 2)
        #expect(Self.heard([Self.face("round", .circle, dx: radius + 9 - 0.5)]) == "round")
        #expect(Self.heard([Self.face("round", .circle, dx: radius + 9 + 0.5)]) == nil)
        let diagonal = (radius + 9 + 0.5) / CGFloat(2).squareRoot()
        #expect(Self.heard([Self.face("round", .circle, dx: diagonal, dy: diagonal)]) == nil, "a circle, every way")
    }

    /// A media face: its rounded square, at the large face's size — its
    /// side reaches farther than a circle's on the diagonal does.
    @Test func aMediaFaceIsMeasuredOnItsRoundedSquare() {
        let outline = MapFocusPick.Outline.plain(shape: Self.media, tier: .large, diameter: nil, config: Self.config)
        let half = CGFloat(Self.config.largeDiameter / 2)
        #expect(outline.halfWidth == half && outline.halfHeight == half)
        #expect(outline.corner > 0 && outline.corner < half, "a rounded square, not a circle")
        #expect(Self.heard([Self.face("media", Self.media, dx: half + 9 - 0.5)]) == "media")
        #expect(Self.heard([Self.face("media", Self.media, dx: half + 9 + 0.5)]) == nil)
        // On the diagonal its corner stands past the circle's outline.
        let diagonal = (half + 9 + 0.5) / CGFloat(2).squareRoot()
        let circle = Self.face("round", .circle, dx: diagonal, dy: diagonal)
        let square = Self.face("media", Self.media, dx: diagonal, dy: diagonal)
        #expect(square.outline.distance(from: Self.spot, centre: square.centre)
            < circle.outline.distance(from: Self.spot, centre: circle.centre))
    }

    /// A text face: its bubble's circle, never its heard tile — nor the
    /// heard face's 88 pt, at the top tier: the plain size.
    @Test func aTextFaceAndTheHeardFaceAreMeasuredAtTheirPlainSize() {
        let radius = CGFloat(Self.config.largeDiameter / 2)
        let heardText = Self.face("text", Self.text, tier: .topFirst, dx: radius + 9 + 0.5)
        #expect(heardText.outline == .circle(radius: radius), "the bubble, not the 140 pt tile")
        #expect(Self.heard([heardText]) == nil)
        #expect(Self.heard([Self.face("text", Self.text, tier: .topFirst, dx: radius + 9 - 0.5)]) == "text")
        let heardMedia = MapFocusPick.Outline.plain(
            shape: Self.media, tier: .topFirst, diameter: nil, config: Self.config
        )
        #expect(heardMedia.halfWidth == radius, "the large face's size, not the heard 88 pt")
        // A smaller tier is measured at its own size, a petal at its own.
        let small = MapFocusPick.Outline.plain(shape: .circle, tier: .small, diameter: nil, config: Self.config)
        #expect(small == .circle(radius: CGFloat(Self.config.smallDiameter / 2)))
        let petal = MapFocusPick.Outline.plain(shape: .circle, tier: .large, diameter: 30, config: Self.config)
        #expect(petal == .circle(radius: 15))
    }

    /// Among the faces in the viewfinder, the nearest to the spot wins.
    @Test func theNearestInTheViewfinderWins() {
        let candidates = [
            Self.face("a", .circle, dx: 20), Self.face("b", Self.media, dx: -8), Self.face("off", .circle, dx: 60),
        ]
        #expect(Self.heard(candidates) == "b")
        #expect(Self.heard([Self.face("off", .circle, dx: 60)]) == nil, "none in the viewfinder: none")
        #expect(Self.heard([]) == nil)
    }

    /// The heard face keeps its place till it leaves the ring by the keep
    /// margin, and a newcomer takes it only clearly nearer.
    @Test func theHeardFaceIsKeptWithinTheMargins() {
        let radius = CGFloat(Self.config.largeDiameter / 2)
        let margin = Self.ring.keepMargin
        let edge = Self.face("a", .circle, dx: radius + 9 + margin / 2)
        #expect(Self.heard([edge]) == nil, "not heard before")
        #expect(Self.heard([edge], keeping: "a") == "a", "heard already: kept")
        #expect(Self.heard([Self.face("a", .circle, dx: radius + 9 + margin + 0.5)], keeping: "a") == nil)
        let near = Self.face("b", .circle, dx: 0)
        let kept = Self.face("a", .circle, dx: Self.ring.switchMargin - 1)
        #expect(Self.heard([kept, near], keeping: "a") == "a", "not clearly nearer")
        let left = Self.face("a", .circle, dx: Self.ring.switchMargin + 1)
        #expect(Self.heard([left, near], keeping: "a") == "b", "clearly nearer")
    }

    /// The dot rule (`-map-heard-viewfinder dot`): the face covers the
    /// centre dot whole.
    @Test func theDotRuleWantsTheDotCovered() {
        let dot = MapFocusViewfinder.dot
        let radius = CGFloat(Self.config.largeDiameter / 2)
        let covering = Self.face("a", .circle, dx: radius - 2 - 0.5)
        let touching = Self.face("a", .circle, dx: radius - 1)
        #expect(MapFocusPick.inViewfinder(dot, spot: Self.spot, among: [covering]) == "a")
        #expect(MapFocusPick.inViewfinder(dot, spot: Self.spot, among: [touching]) == nil)
    }

    /// A candidate with no outline is measured to its centre.
    @Test func aPointCandidateIsMeasuredToItsCentre() {
        let point = MapFocusPick.Candidate(id: "p", centre: CGPoint(x: Self.spot.x + 8, y: Self.spot.y))
        #expect(Self.heard([point]) == "p")
        let away = MapFocusPick.Candidate(id: "p", centre: CGPoint(x: Self.spot.x + 10, y: Self.spot.y))
        #expect(Self.heard([away]) == nil)
    }
}
