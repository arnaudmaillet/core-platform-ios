import Foundation
import Testing
import UIKit
@testable import Maps

/// ONE rule for a map face's rim (#2792, the owner 2026-12-08): an icon
/// floats bare; a cover, an avatar or a name keeps the rim — on the map, in
/// the flight, at the close. A bare face's halo and drop start where its disc
/// visibly ends, and a badged one's drop follows the mark's cut all the way.
@MainActor
struct MapFaceRimTests {
    /// The table, and every reader of the faces engine answering from it.
    @Test func theContractsTable() throws {
        #expect(MapFaceRim.Kind.allCases.filter(MapFaceRim.wearsRim) == [.cover, .name, .avatar])
        #expect(MapFacesModel.rimWidth == MapFaceRim.width)
        #expect(MapFacesRenderer.rim(dark: true) == MapFaceRim.color(dark: true))
        let image = try #require(MapFacePicture.square(side: 4) { _, _ in })
        let pictures: [(MapFacePicture, MapFaceRim.Kind)] = [
            (MapFacePicture(content: .cover(image, preview: nil)), .cover),
            (MapFacePicture(content: .icon(image)), .icon),
            (MapFacePicture(content: .avatar(image)), .avatar),
            (MapFacePicture(content: .name("Ada")), .name),
        ]
        for (picture, kind) in pictures {
            #expect(picture.rimKind == kind)
            #expect(picture.isBare == !MapFaceRim.wearsRim(kind), "\(kind) disagrees with the rule")
        }
    }

    /// The flight card agrees with its face on the map, kind by kind: an
    /// avatar keeps its ring, like a cover (the owner, 2026-12-08) — a page
    /// window takes it, its reveal closes on a ground; an icon flies bare.
    @Test func theFlightCardWearsTheRingItsFaceWears() throws {
        let image = try #require(MapFacePicture.square(side: 8) { _, _ in })
        let cover = PinCardView()
        cover.setFace(.media)
        #expect(cover.rimKind == .cover && cover.wearsRim)
        let name = PinCardView()
        name.setFace(.text)
        #expect(name.rimKind == .name && name.wearsRim)
        name.wearRing(color: .white, width: 1.5)
        #expect(name.zoomRestingRim != nil && !MapPinRevealSource.closesOnNothing(name, face: .text))
        let avatar = PinCardView()
        avatar.setFace(.text)
        avatar.setTextAvatar(UIImage(cgImage: image))
        avatar.wearRing(color: .white, width: 1.5)
        #expect(avatar.rimKind == .avatar && avatar.wearsRim)
        #expect(avatar.zoomRestingRim != nil, "an avatar's ring is lost to its page window")
        #expect(!MapPinRevealSource.closesOnNothing(avatar, face: .text), "an avatar's window closes on nothing")
        let icon = PinCardView()
        icon.setFace(.icon)
        #expect(icon.rimKind == .icon && !icon.wearsRim)
    }

    /// A bare face's halo and drop start a rim inside its outline, where its
    /// disc ends; a rimmed face's at its outline; a dot's at its circle.
    @Test func aBareFaceVisiblyEndsARimInside() {
        let bare = MapFaceSlot(id: "a", centre: .zero, radius: 30, isDot: false, tier: .large, isBare: true)
        let rimmed = MapFaceSlot(id: "b", centre: .zero, radius: 30, isDot: false, tier: .large)
        let dot = MapFaceSlot(id: "c", centre: .zero, radius: 4, isDot: true, tier: .dot, isBare: true)
        #expect(bare.visibleRadius == 30 - Double(MapFaceRim.width))
        #expect(rimmed.visibleRadius == 30 && dot.visibleRadius == 4)
    }

    /// The halo at rest (one component, #2792): round a bare face's disc,
    /// a rimmed face's outline; the face's shader draws no halo of its own.
    @Test func theRestingHaloStartsAtTheVisibleEdge() {
        let screen = CGSize(width: 400, height: 800)
        let bare = MapFaceSlot(id: "a", centre: CGPoint(x: 80, y: 90), radius: 30, isDot: false, tier: .large,
                               isBare: true, isMarked: true)
        let resting = MapHaloHandoffUniforms.resting(on: MapHaloShape(bare), level: 0, brightness: 1, viewSize: screen)
        #expect(resting.to == SIMD4(80, 90, Float(30 - MapFaceRim.width), 1))
        #expect(resting.cuts.y == 1 && resting.cuts.x == 0)
        let cover = MapFaceSlot(id: "b", centre: .zero, radius: 30, isDot: false, tier: .large)
        let rimmed = MapHaloHandoffUniforms.resting(on: MapHaloShape(cover), level: 0, brightness: 1, viewSize: screen)
        #expect(rimmed.to.z == 30 && rimmed.cuts.y == 0)
        #expect(!MapFacesShaders.source.contains("heardHalo("), "the faces draw a second halo")
    }

    /// Only a bare badged face cuts its halo: a rimmed one's rim closes the
    /// cut, an unbadged one has none, a dot is a circle.
    @Test func onlyABareBadgedFaceCutsItsHalo() {
        func slot(bare: Bool, marked: Bool, dot: Bool = false) -> MapFaceSlot {
            MapFaceSlot(id: "a", centre: .zero, radius: 30, isDot: dot, tier: .large, isBare: bare, isMarked: marked)
        }
        #expect(slot(bare: true, marked: true).cutsHalo)
        #expect(!slot(bare: false, marked: true).cutsHalo && !slot(bare: true, marked: false).cutsHalo)
        #expect(!slot(bare: true, marked: true, dot: true).cutsHalo)
    }

    /// The jump the owner saw (2026-12-08): the drop joined a badged icon
    /// round its badge and the cut snapped in once it landed. The drop now
    /// carries each end's cut and sizes from its first frame, so its shape
    /// there IS the face's halo when it lands.
    @Test func theDropCarriesTheMarksCutFromItsFirstFrame() throws {
        let cover = MapFaceSlot(id: "a", centre: CGPoint(x: 100, y: 300), radius: 30, isDot: false, tier: .topFirst)
        let icon = MapFaceSlot(
            id: "b", centre: CGPoint(x: 250, y: 420), radius: 24, isDot: false, tier: .topSecond,
            isBare: true, isMarked: true
        )
        let screen = CGSize(width: 400, height: 800)
        let handoff = try #require(MapHaloHandoff.begin(
            from: ("a", cover), to: ("b", icon), level: 0.6, reduceMotion: false, viewSize: screen, now: 10
        ))
        let first = handoff.uniforms(at: 10, viewSize: screen)
        #expect(first.cuts.x == 0 && first.cuts.y == 1 && first.cuts.z == MapFaceRim.width)
        #expect(first.outlines == SIMD4(30, 30, 24, Float(24 - MapFaceRim.width)))
        let source = MapFacesShaders.source
        #expect(source.contains("handoffCutShape(p, h.to.xy, h.outlines.z, h.cuts.z"), "the joined face's cut")
        #expect(source.contains("handoffCutShape(p, h.from.xy, h.outlines.x, h.cuts.z"), "the left face's cut")
        #expect(source.contains("d += melt * melt *"), "the drop's full disc wraps the badge until it is gone")
    }

    /// The avatar's rim runs ROUND its badge's cut (the owner, 2026-12-08:
    /// it englobes the avatar only): the picture's flag, the slot's halo, the
    /// shader's cut-following rim. A cover keeps its closed outline.
    @Test func anAvatarsRimRunsRoundItsBadge() throws {
        #expect(MapFaceRim.Kind.allCases.filter(MapFaceRim.rimFollowsCut) == [.avatar])
        let image = try #require(MapFacePicture.square(side: 4) { _, _ in })
        #expect(MapFacePicture(content: .avatar(image)).rimFollowsCut)
        #expect(!MapFacePicture(content: .cover(image, preview: nil)).rimFollowsCut)
        let avatar = MapFaceSlot(
            id: "a", centre: .zero, radius: 30, isDot: false, tier: .large, isMarked: true, rimFollowsCut: true
        )
        #expect(avatar.cutsHalo && avatar.visibleRadius == 30)
        let source = MapFacesShaders.source
        #expect(source.contains("(in.flags & \(MapFaceInstance.Flags.cutRim)u)"), "the shader ignores the flag")
        #expect(source.contains("coverage(dCut - in.rimPx) * aDisc"), "the rim closes over the cut")
        #expect(source.contains("return d + (outlineR - rim) - r;"), "the halo lands off the rim round the cut")
    }
}
