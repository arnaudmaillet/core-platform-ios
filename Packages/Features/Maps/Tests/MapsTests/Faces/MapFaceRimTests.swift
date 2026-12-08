import Foundation
import Testing
import UIKit
@testable import Maps

/// ONE rule for a map face's rim (#2792, the owner 2026-12-08): an icon or an
/// avatar floats bare, a cover or a name keeps the rim — on the map, in the
/// flight, at the close. And a bare face's halo and drop start where its disc
/// visibly ends.
@MainActor
struct MapFaceRimTests {
    /// The table, and every reader of the faces engine answering from it.
    @Test func theContractsTable() throws {
        #expect(MapFaceRim.Kind.allCases.filter(MapFaceRim.wearsRim) == [.cover, .name])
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
    /// avatar flies bare — no ring at the tap, none for a page window — and
    /// its reveal closes onto nothing; a name keeps its ring.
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
        #expect(avatar.rimKind == .avatar && !avatar.wearsRim)
        #expect(avatar.zoomRestingRim == nil, "an avatar hands a page window a rim")
        #expect(MapPinRevealSource.closesOnNothing(avatar, face: .text), "an avatar's window closes on a ground")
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

    /// The shader: a bare face's halo is measured from its disc's edge, its
    /// mark's cut included; a rimmed face's from its outline.
    @Test func theHaloStartsAtTheVisibleEdgeInTheShader() {
        let source = MapFacesShaders.source
        #expect(source.contains("dpxFace + in.rimPx;"), "a bare face's halo starts at its outline")
        #expect(source.contains("heardHalo(in.local, dHalo,"), "the halo ignores the visible edge")
        #expect(source.contains("float dHalo = dpxFace;"), "a rimmed face's halo moved")
    }
}
