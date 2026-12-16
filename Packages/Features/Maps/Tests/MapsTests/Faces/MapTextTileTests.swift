import CoreGraphics
import Testing
import Transitions
import UIKit
@testable import Maps

// A heard text post's tile (#2952): its size by its text, the words' fade
// as the bubble grows into it, the room the neighbours make, and the hero's
// landing on it.

/// A type of fixed widths, so the rule's arithmetic is the test's: 8 pt a
/// character at 16 pt (10 at 20), lines 1.2 times the size, broken on words.
struct FixedTileType: MapTextTile.Measuring {
    func lineHeight(size: Double) -> Double { size * 1.2 }

    func width(of text: String, size: Double) -> Double { Double(text.count) * size / 2 }

    func lines(of text: String, size: Double, width: Double) -> [String] {
        var lines: [String] = []
        var line = ""
        for word in text.split(separator: " ") {
            let next = line.isEmpty ? String(word) : line + " " + word
            if self.width(of: next, size: size) > width, !line.isEmpty {
                lines.append(line)
                line = String(word)
            } else {
                line = next
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }
}

/// The tile's size: its width, its lines, a short post, its least width,
/// its height by its lines.
struct MapTextTileSizeTests {
    static let screen = 402.0
    static let type = FixedTileType()

    static func tile(_ text: String, voice: Bool = false) -> MapTextTile? {
        MapTextTile.of(text, hasVoice: voice, screenWidth: screen, measure: type)
    }

    /// 60 % of the screen: 241 pt, a 213 pt column — 26 characters at 16 pt.
    @Test func aLongPostShowsThreeLinesAcrossSixtyPercentOfTheScreenAndIsCut() throws {
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        let tile = try #require(Self.tile(words))
        #expect(tile.width == 241 && tile.lines.count == 3 && tile.isTruncated && !tile.isShort)
        #expect(tile.fontSize == 16)
        // 3 × 19.2 + 2 × 14.
        #expect(abs(tile.height - 85.6) < 1e-9)
        #expect(tile.ratio > 2.7 && tile.ratio < 3, "its own ratio: wide and low")
        #expect(tile.shownWords == tile.lines.joined(separator: " "))
    }

    /// The owner's device check (2026-12-15): rather than a fade, a classic
    /// tail truncation — the third line runs on into the next words to its
    /// column's end and stops with "…", cut at a character as a label's.
    @Test func aPostThatSaysMoreEndsItsLastLineWithAnEllipsis() throws {
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        let tile = try #require(Self.tile(words))
        let column = MapTextTile.column(screenWidth: Self.screen)
        let broken = Self.type.lines(of: words, size: 16, width: column)
        #expect(Array(tile.lines.prefix(2)) == Array(broken.prefix(2)), "the first lines as they break")
        let last = try #require(tile.lines.last)
        #expect(last.hasSuffix("…") && Self.type.width(of: last, size: 16) <= column)
        // 26 characters fit the 213 pt column at 8 pt each: 25 and the "…",
        // into the next line's words.
        #expect(last.count == 26 && last.count > broken[2].count, "\(last)")
        let rest = broken[2...].joined(separator: " ")
        #expect(rest.hasPrefix(String(last.dropLast())))
    }

    @Test func theTailTruncationDropsTheSpacesBeforeItsEllipsis() {
        let cut = MapTextTile.truncatedTail("lorem ipsum dolor", size: 16, width: 8 * 7, measure: Self.type)
        #expect(cut == "lorem…", "\(cut)")
        #expect(MapTextTile.truncatedTail("lorem", size: 16, width: 4, measure: Self.type) == "…")
    }

    @Test func theHeightFollowsTheTextTwoLinesNoEmptyRoom() throws {
        let tile = try #require(Self.tile("a post that says rather more than one line"))
        #expect(tile.lines.count == 2 && !tile.isTruncated && tile.width == 241)
        #expect(!tile.lines.contains { $0.hasSuffix(MapTextTile.ellipsis) }, "all its words: no \"…\"")
        #expect(abs(tile.height - 66.4) < 1e-9)
    }

    @Test func aShortPostIsOneLargerLineInATileNarrowedToItNeverUnderTheLeast() throws {
        let short = try #require(Self.tile("Golden hour"))
        #expect(short.isShort && short.fontSize == 20 && short.lines == ["Golden hour"])
        // 11 × 10 + 28 = 138.
        #expect(short.width == 138 && abs(short.height - 52) < 1e-9)
        let emoji = try #require(Self.tile("🔥"))
        #expect(emoji.isShort && emoji.width == 120, "never narrower than 120 pt")
    }

    /// Too long for one line at 20 pt, short enough at 16: one line at the
    /// body's size, the tile its width.
    @Test func oneBodyLineNarrowsTheTileToo() throws {
        // 24 characters: 240 pt at 20 pt, 192 at 16 pt in a 213 pt column.
        let tile = try #require(Self.tile("Golden hour at the pier!"))
        #expect(!tile.isShort && tile.fontSize == 16 && tile.lines.count == 1)
        #expect(tile.width == 192 + 28 && abs(tile.height - 47.2) < 1e-9)
    }

    @Test func blankLinesGoAndNoWordsIsNoTile() throws {
        #expect(Self.tile("") == nil && Self.tile("  \n \n") == nil)
        #expect(MapTextTile.paragraphs(of: "one\n\n\n two ") == ["one", "two"])
        let two = try #require(Self.tile("first line\n\nsecond line"))
        #expect(two.lines == ["first line", "second line"] && !two.isShort)
    }

    @Test func aVoicePostWearsThePanelAndAtMostTwoLines() throws {
        let alone = try #require(Self.tile("", voice: true))
        #expect(alone.hasVoice && alone.lines.isEmpty && alone.width == 241 && alone.height == 28 + 44)
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        let spoken = try #require(Self.tile(words, voice: true))
        #expect(spoken.lines.count == 2 && spoken.isTruncated && spoken.lines[1].hasSuffix(MapTextTile.ellipsis))
        #expect(abs(spoken.height - (28 + 44 + 6 + 2 * 19.2)) < 1e-9)
    }

    /// The real type (Core Text, the system font): the owner's numbers —
    /// ~84–88 pt at three lines, ~64–68 at two.
    @Test func theSystemTypeGivesTheOwnersHeights() throws {
        let type = MapTextTileType()
        let three = try #require(MapTextTile.of(
            String(repeating: "A post about the light on the river tonight. ", count: 6), screenWidth: 402, measure: type
        ))
        #expect(three.lines.count == 3 && three.isTruncated)
        let last = try #require(three.lines.last)
        #expect(last.hasSuffix(MapTextTile.ellipsis), "\(last)")
        #expect(type.width(of: last, size: three.fontSize) <= MapTextTile.column(screenWidth: 402), "fits its column")
        #expect(three.height >= 84 && three.height <= 88, "\(three.height)")
        let two = try #require(MapTextTile.of(
            "A post about the light on the river tonight.", screenWidth: 402, measure: type
        ))
        #expect(two.lines.count == 2, "\(two.lines)")
        #expect(two.height >= 64 && two.height <= 68, "\(two.height)")
    }

    /// The placement reads it as a tile at the first top tier only: its
    /// area's side and its ratio there, its bubble's circle anywhere else.
    @Test func itIsThePlacementsShapeAtTheFirstTopTierOnly() throws {
        let tile = try #require(Self.tile(Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")))
        var shape = PlacementShape.circle
        shape.tile = tile.placement
        #expect(shape.at(.topFirst).aspect == tile.ratio && shape.at(.topFirst).corner == MapFaceShape.squareCorner)
        #expect(shape.at(.topSecond) == .circle && shape.at(.large) == .circle)
        let config = PlacementConfig.default
        #expect(abs(config.radius(of: .topFirst, shape: shape) * 2 - tile.side) < 1e-9)
        #expect(config.radius(of: .topSecond, shape: shape) == config.radius(of: .topSecond))
        let halves = PlacementShape.halves(radius: tile.side / 2, aspect: tile.ratio)
        #expect(abs(halves.width * 2 - tile.width) < 1e-9 && abs(halves.height * 2 - tile.height) < 1e-9)
    }
}

/// The words as the bubble grows into its tile (#2952): in past 60 % of the
/// growth, out first as it shrinks; the icon keeps its size and goes as the
/// face widens; under Reduce Motion a cross-fade in time.
struct MapTextTileFadeTests {
    @Test func theGrowthIsTheAspectsWayFromTheBubbleToTheTile() {
        let ratio = 2.8
        #expect(MapTextTileFade.growth(aspect: 1, ratio: ratio) == 0)
        #expect(MapTextTileFade.growth(aspect: ratio, ratio: ratio) == 1)
        #expect(abs(MapTextTileFade.growth(aspect: ratio.squareRoot(), ratio: ratio) - 0.5) < 1e-12)
        // The scrub mixes the aspect through its log: the growth is the slide's.
        let mixed = MapFaceVisualShape.mix(
            MapFaceVisualShape(aspect: 1, corner: 1), MapFaceVisualShape(aspect: ratio, corner: 0.8), weight: 0.3
        )
        #expect(abs(MapTextTileFade.growth(aspect: mixed.aspect, ratio: ratio) - 0.3) < 1e-12)
    }

    @Test func theWordsComeInPastSixtyPercentAndGoFirst() {
        for growth in stride(from: 0.0, through: 0.6, by: 0.05) {
            #expect(MapTextTileFade.text(growth: growth) == 0, "no letter before 60 %: \(growth)")
        }
        #expect(abs(MapTextTileFade.text(growth: 0.8) - 0.5) < 1e-9)
        #expect(MapTextTileFade.text(growth: 1) == 1)
        // Leaving, the same way back: at 60 % of the way out they are gone,
        // while the face is still well wider than its bubble.
        #expect(MapTextTileFade.text(growth: 0.6) == 0 && MapTextTileFade.icon(aspect: pow(2.8, 0.6)) < 0.5)
    }

    @Test func theIconGoesAsTheFaceWidensWhicheverWay() {
        #expect(MapTextTileFade.icon(aspect: 1) == 1 && MapTextTileFade.icon(aspect: 1.2) == 1)
        #expect(MapTextTileFade.icon(aspect: 1.8) == 0 && MapTextTileFade.icon(aspect: 3) == 0)
        #expect(MapTextTileFade.icon(aspect: 1 / 1.5) == MapTextTileFade.icon(aspect: 1.5))
        #expect(MapTextTileFade.icon(aspect: 1.5) > 0 && MapTextTileFade.icon(aspect: 1.5) < 1)
    }

    @Test func underReduceMotionTheWordsCrossFadeInTime() {
        #expect(MapTextTileFade.step(0, toward: 1, elapsed: 0.1, reducesMotion: false) == 1)
        let first = MapTextTileFade.step(0, toward: 1, elapsed: 0.1, reducesMotion: true)
        #expect(abs(first - 0.4) < 1e-12)
        #expect(MapTextTileFade.step(first, toward: 1, elapsed: 1, reducesMotion: true) == 1)
        #expect(MapTextTileFade.step(1, toward: 0, elapsed: 0.05, reducesMotion: true) == 0.8)
    }
}

/// The neighbours make room (#2952): the tile is the first top tier's
/// shape, so the pass places it at its size and nothing overlaps it — as for
/// the heard media (#2811).
struct MapTextTilePlacementTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)

    func candidate(_ id: String, at point: CGPoint, score: Double, tile: PlacementShape.Tile?) -> PlacementCandidate {
        let visible = camera.visible
        let anchor = MapPoint(x: visible.minX + point.x / camera.scale, y: visible.minY + point.y / camera.scale)
        var shape = PlacementShape.circle
        shape.tile = tile
        return PlacementCandidate(
            id: id, anchor: anchor, priority: PlacementPriority(rank: .rest, score: score), shape: shape
        )
    }

    /// The faces and dots `layout` places, as the model draws them at rest.
    func slots(_ candidates: [PlacementCandidate], _ layout: PlacementLayout) -> [MapFaceSlot] {
        var model = MapFacesModel(placement: .map)
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority,
                isLocked: false, shape: candidate.shape.isCircle ? .circle : .square
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
            model.setTile(candidate.shape.tile, for: candidate.id, at: 0)
        }
        model.apply(layout, at: 0)
        model.step(at: 5)
        let projection = camera.projection
        return model.slots { anchor in
            projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        }
    }

    @Test func theNeighboursMakeRoomForTheTileAndNothingOverlapsIt() throws {
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        let tile = try #require(MapTextTile.of(words, screenWidth: 402, measure: FixedTileType()))
        let text = candidate("text", at: CGPoint(x: 200, y: 400), score: 900, tile: tile.placement)
        let field = PlacementFixtures.field(count: 400, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 2952)
            .enumerated().map { number, candidate in
                var shaped = candidate
                if number % 2 == 1 { shaped.shape = MapFaceShape.square.outline }
                return shaped
            }
        let candidates = [text] + field
        let index = PlacementIndex(candidates)
        // The map's config: its corner rule (#2949) and its bubble gap (#2925).
        let resting = PlacementEngine.layout(camera.snapshot(index, config: .map))
        let layouts = PlacementEngine.layouts(camera.snapshot(index, previous: resting, config: .map).with(
            topIDs: ["text"], previous: resting
        ))
        #expect(layouts.shown.entries.first?.tier == .topFirst)
        let slots = slots(candidates, layouts.shown)
        let drawn = try #require(slots.first { $0.id == "text" })
        #expect(abs(drawn.frame.width - tile.width) < 0.01 && abs(drawn.frame.height - tile.height) < 0.01,
                "\(drawn.frame.size)")
        // Its corner is its size's (#2949) on its short side: a card, not a capsule.
        let short = tile.height / 2
        let corner = MapFaceCornerRule.shipped.cornerPoints(MapFaceShape.squareCorner, shortHalf: short)
        #expect(abs(drawn.corner - corner) < 0.01 && drawn.corner < short * 0.8)
        #expect(MapFacesQA.overlaps(slots.filter { !$0.isDot }) == 0)
        #expect(MapFacesQA.coveredCentres(slots) == 0)
        // The faces the tile would cover were moved off it, or made smaller.
        let moved = layouts.shown.entries.filter { entry in
            resting.entries.first { $0.id == entry.id }.map { $0.offset != entry.offset || $0.tier != entry.tier }
                ?? false
        }
        #expect(!moved.isEmpty, "the tile took room")
    }

    /// Not focused, the same post is a bubble: a circle at its tier's size.
    @Test func anotherTopRankKeepsTheBubble() {
        var model = MapFacesModel(placement: .map)
        model.upsert(id: "t", coordinate: .init(latitude: 48.85, longitude: 2.35), priority: .init(rank: .rest, score: 1),
                     isLocked: false, shape: .circle)
        model.setPicture(cell: 1, for: "t", at: 0)
        let tile = PlacementShape.Tile(aspect: 2.8, side: 140, corner: MapFaceShape.squareCorner)
        model.setTile(tile, for: "t", at: 0)
        let region = MapRect(x: 0, y: 0, width: 1, height: 1)
        model.apply(PlacementLayout(entries: [PlacementEntry(id: "t", tier: .topSecond, offset: .zero)], region: region,
                                    considered: 1), at: 0)
        model.step(at: 5)
        #expect(model.records["t"]?.current.aspect == 1 && model.records["t"]?.current.corner == 1)
        model.apply(PlacementLayout(entries: [PlacementEntry(id: "t", tier: .topFirst, offset: .zero)], region: region,
                                    considered: 1), at: 5)
        model.step(at: 10)
        let now = model.records["t"]?.current
        #expect(abs((now?.aspect ?? 0) - 2.8) < 1e-6 && now?.corner == MapFaceShape.squareCorner)
        #expect(abs((now?.scale ?? 0) * model.largestDiameter - 140) < 1e-6)
    }
}

/// The hero lands on the tile (#2952): the face's outline is the tile's —
/// its size, its ratio, the corner its short side draws (#2949) — so the
/// card states the tile's exponent and the close lands on it, no jump.
@MainActor
struct MapTextTileHeroTests {
    @Test func theTilesOutlineIsWhatTheCardLandsOn() throws {
        var model = MapFacesModel(placement: .map)
        model.upsert(id: "t", coordinate: .init(latitude: 48.85, longitude: 2.35), priority: .init(rank: .rest, score: 1),
                     isLocked: false, shape: .circle)
        model.setPicture(cell: 1, for: "t", at: 0)
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        let tile = try #require(MapTextTile.of(words, screenWidth: 402, measure: FixedTileType()))
        model.setTile(tile.placement, for: "t", at: 0)
        model.apply(PlacementLayout(entries: [PlacementEntry(id: "t", tier: .topFirst, offset: .zero)],
                                    region: MapRect(x: 0, y: 0, width: 1, height: 1), considered: 1), at: 0)
        model.step(at: 5)
        let now = try #require(model.records["t"]?.current)
        let outline = model.outline(of: now)
        let halves = outline.halves
        #expect(abs(halves.width * 2 - tile.width) < 1e-6 && abs(halves.height * 2 - tile.height) < 1e-6)
        // The corner the hero reads (`markerCorner`) and its exponent
        // (`markerExponent`): the size's, on the short side.
        let short = tile.height / 2
        let expected = MapFaceCornerRule.shipped.corner(MapFaceShape.squareCorner, side: tile.height)
        #expect(abs(outline.corner - short * expected) < 1e-6)
        let exponent = MapFaceShape.exponent(corner: outline.corner / short)
        #expect(exponent > MapFaceShape.tileExponent && exponent <= 3.5)
        // The card states it, as a media face's does.
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: tile.width, height: tile.height))
        card.setFace(.media)
        card.outlineExponent = CGFloat(exponent)
        #expect(card.zoomRestingOutline == ZoomRestingOutline(exponent: CGFloat(exponent)))
    }

    /// The tile's words keep their size on the card's frame (#2952): the
    /// flight's first frame is the tile, never its words shrunk — a media
    /// face's cover still flies by transform (#539), as the row's stories'.
    @Test func theTilesWordsNeverFlyByTransformAMediaCoverDoes() throws {
        let words = Array(repeating: "lorem ipsum dolor", count: 8).joined(separator: " ")
        let tile = try #require(MapTextTile.of(words, screenWidth: 402, measure: MapTextTileType()))
        let art = MapTextTileArt(tile: tile, inks: .light, scale: 3, rules: .shipped)
        let picture = UIImage(cgImage: try #require(art.draw()), scale: 3, orientation: .up)
        let media = PinCardView(frame: CGRect(x: 0, y: 0, width: 134, height: 168))
        media.setFace(.media)
        media.imageView.image = picture
        #expect(media.zoomStillMediaSurface != nil, "a media cover flies by transform")
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: tile.width, height: tile.height))
        card.setFace(.media)
        card.imageView.image = picture
        card.imageView.contentMode = .center
        #expect(card.zoomStillMediaSurface == nil, "the tile's words were flown by transform")
        card.frame = CGRect(x: 0, y: 0, width: 440, height: 956)
        card.layoutIfNeeded()
        #expect(card.imageView.bounds.size == card.bounds.size, "the words ride the card's frame")
    }

    /// A tile flies through the one hero; under Reduce Motion it slides in
    /// as every face; a bubble keeps the platform's push (#2015).
    @Test func aTileFliesABubblePushes() {
        #expect(MapMarkerPresentation(face: .text, showsTile: true, reducesMotion: false) == .hero)
        #expect(MapMarkerPresentation(face: .text, showsTile: true, reducesMotion: true) == .plainPush)
        #expect(MapMarkerPresentation(face: .text, showsTile: false, reducesMotion: false) == .plainPush)
        #expect(MapMarkerPresentation(face: .media, showsTile: false, reducesMotion: false) == .hero)
    }

    /// VoiceOver reads the shown lines with the post (#2925's reading).
    @Test func voiceOverReadsTheShownLines() {
        let label = MapFacesAccessibility.spokenLabel(
            name: "Léa", relation: nil, age: "2 hours ago", kind: .text, lines: "Golden hour at the pier",
            place: "Belleville", isNew: false, isHeard: false
        )
        #expect(label == "Léa, 2 hours ago, text, \u{201C}Golden hour at the pier\u{201D}, Belleville")
    }
}

/// The tile's picture: the face in its middle 96 %, the text posts' ground.
struct MapTextTileArtTests {
    @Test func thePictureIsTheFaceLaidForTheShadersSampling() throws {
        let tile = try #require(MapTextTile.of("Golden hour", screenWidth: 402, measure: MapTextTileType()))
        let art = MapTextTileArt(tile: tile, inks: .light, scale: 3, rules: .shipped)
        let image = try #require(art.draw())
        #expect(image.width == Int((tile.width * 3 / 0.96).rounded(.up)))
        #expect(abs(Double(image.width) / Double(image.height) - tile.ratio) < 0.02)
        let pixels = try #require(MapTextTilePixels.of(image, key: "k"))
        #expect(pixels.bytes.count == image.width * image.height * 4)
        // The corner is the ground: white, opaque.
        let white: [UInt8] = [255, 255, 255, 255]
        #expect(Array(pixels.bytes.prefix(4)) == white)
        let dark = try #require(MapTextTileArt(tile: tile, inks: .dark, scale: 3, rules: .shipped).draw())
        let darkPixels = try #require(MapTextTilePixels.of(dark, key: "d"))
        #expect(darkPixels.bytes[0] < 40 && darkPixels.bytes[3] == 255)
    }
}
