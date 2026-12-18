import Testing
import UIKit
import MediaCore
@testable import Maps

/// The icon face's FLOOR: a marker is never blank.
///
/// ⚠️ SINCE #1504 (the owner 2026-10-21) A BARE EMOTE FACE IS NOT SHOWN AT
/// ALL: the marker appears with its emote, and never draws a stand-in — no
/// author's disc, no skeleton. "Never blank" now means "never a drawn
/// placeholder": an unshown card that is not tappable either.
///
/// `Face.of` promises `.icon` on the strength of an ID — an id the catalogue
/// may not be able to honour. A cold cache, a decode failure, a
/// memory-pressure eviction, or a fleet build where the id resolves to nothing
/// all end with the card holding a face whose artwork never came. `.icon` also
/// hides the cover host, because an icon's alpha IS its shape and the host's
/// opaque ground would otherwise draw a grey square exactly the size of the
/// marker. Those two facts together used to leave a marker drawing NOTHING.
///
/// The fix deliberately does NOT make the face follow the art: the face is read
/// from outside (the flight's resting radius, the cluster's
/// idempotence key), and `MapClusterAnnotationView` gates the icon FETCH on
/// `face == .icon` — so a face derived from a cold cache would never ask for the
/// artwork at all. What follows the art is one boolean underneath it.
@MainActor
struct PinCardIconFloorTests {
    private static let side: CGFloat = 56

    private func makeCard(_ face: PinCardView.Face) -> PinCardView {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        card.setFace(face)
        return card
    }

    /// A 2x2 sheet of one frame — enough to be art, small enough to cost nothing.
    private func art() -> AnimatedIconArt {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.systemPink.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        return .sheet(AnimatedIconSheet(sheet: image, frameCount: 1, columns: 1, frameDuration: 0.1))
    }

    @Test func anIconWithNoArtIsNotShown() {
        let card = makeCard(.icon)
        #expect(card.wornIcon == nil)
        #expect(card.isAwaitingIcon)
        #expect(card.alpha == 0, "a bare emote marker must not be drawn (#1504)")
        #expect(!card.debugTextFaceIsVisible, "no author's disc standing in")
        #expect(card.ringView.isHidden)
    }

    /// Art landing — at once off a window — shows the marker.
    @Test func theMarkerAppearsWithItsArt() {
        let card = makeCard(.icon)
        card.setIcon((art(), 0))
        #expect(!card.isAwaitingIcon)
        #expect(card.alpha == 1)
        #expect(card.debugIconFaceIsVisible)
    }

    /// ⚠️ A CARD'S ALPHA IS ITS OWNER'S (#1638): a transition may fade the
    /// card itself, and re-rounding or re-dressing it on every pose must not
    /// put it back — that was the marker's media flashing in a grab, and
    /// filling it on a grab let go short.
    @Test(arguments: PinCardIconFloorTests.shownFaces)
    func anOwnersAlphaSurvivesTheCardBeingReshaped(face: PinCardView.Face) {
        let card = makeCard(face)
        #expect(card.alpha == 1, "guard: a shown face starts shown")
        card.alpha = 0
        card.setCornerRadius(200)
        card.setDress(MapMarkerDress())
        card.setIcon(face == .icon ? (art(), 0) : nil)
        card.setFace(face)
        #expect(card.alpha == 0, "the card's own rule overrode its owner's alpha")
    }

    nonisolated static let shownFaces: [PinCardView.Face] = [.media, .text]

    /// …and an emote still hidden waiting for its art still appears once,
    /// when the art lands — the rule's own change, which it does write.
    @Test func anAwaitedEmoteStillAppearsOnceItsArtLands() {
        let card = makeCard(.icon)
        #expect(card.alpha == 0)
        card.setCornerRadius(20)
        #expect(card.alpha == 0)
        card.setIcon((art(), 0))
        #expect(card.alpha == 1)
    }

    /// The disc never comes back for an icon, with or without art.
    @Test func theDiscNeverStandsInForAnIcon() {
        let card = makeCard(.icon)
        #expect(!card.debugTextFaceIsVisible)
        card.setIcon((art(), 0))
        #expect(!card.debugTextFaceIsVisible)
        #expect(card.debugIconFaceIsVisible)
        // And the ring keeps the icon's own square geometry.
        #expect(card.ringView.isHidden)
        #expect(card.ringView.layer.cornerRadius == PinCardView.Face.icon.cornerRadius)
    }

    /// ⚠️ The two callers write the art on OPPOSITE sides of the face — a pin
    /// faces then strips, a cluster strips then faces. A rule evaluated in only
    /// one of them is right for only one of them.
    @Test func theFloorIsCorrectInBothCallerOrders() {
        let pinOrder = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        pinOrder.setFace(.icon)
        pinOrder.setIcon(nil)
        #expect(pinOrder.alpha == 0, "face-then-strip must leave the bare marker unshown")

        let clusterOrder = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        clusterOrder.setIcon(nil)
        clusterOrder.setFace(.icon)
        #expect(clusterOrder.alpha == 0, "strip-then-face too")

        let recycled = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        recycled.setIcon((art(), 0))
        recycled.setFace(.icon)
        recycled.setIcon(nil)
        #expect(recycled.alpha == 0, "a recycled view stripped after facing must not draw its old art")
    }

    /// The whole point of not moving the face: everything read from outside
    /// stays put whether or not the artwork arrived.
    @Test func aBareIconIsGeometricallyIdenticalToADressedOne() {
        let bare = makeCard(.icon)
        let dressed = makeCard(.icon)
        dressed.setIcon((art(), 0))

        #expect(bare.face == dressed.face)
        #expect(bare.face == .icon, "the face must NOT follow the art")
        #expect(bare.layer.cornerRadius == dressed.layer.cornerRadius)
        #expect(bare.bounds.size == dressed.bounds.size)
    }

    /// The stand-ins the transitions fly are built from scratch and never see
    /// the marker's own floor, so they need their own.
    ///
    /// ⚠️ This is the hole the resting marker did not have: `setFace(.icon)`
    /// hides the cover host, and a fresh card that is never told about the
    /// artwork draws nothing at all. A blank flight is harder to notice than a
    /// blank marker — it is on screen for a third of a second.
    @Test func aStandInWithNoIconIsNotBlank() {
        let standIn = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        standIn.setFace(.icon)
        standIn.setIcon(nil)
        #expect(standIn.alpha == 0, "a bare stand-in draws nothing either")

        let dressed = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        dressed.setFace(.icon)
        dressed.setIcon((art(), 0))
        #expect(!dressed.debugTextFaceIsVisible)
        #expect(dressed.debugIconFaceIsVisible)
    }

    /// The shadow follows the ART, not the face.
    ///
    /// A dressed icon gets none: a pathless shadow is re-derived from the
    /// composited alpha every frame once the contents animate, and a
    /// rectangular path behind transparent artwork draws a box. A BARE icon is
    /// drawing an opaque, still disc, so it lifts like the text marker it stands
    /// in for — without this it looked sunken into the map.
    @Test func theShadowFollowsTheArtNotTheFace() {
        let dressed = CALayer()
        PinCardView.applyPinShadow(to: dressed, face: .icon, hasArt: true)
        #expect(dressed.shadowOpacity == 0)

        let bare = CALayer()
        PinCardView.applyPinShadow(to: bare, face: .icon, hasArt: false)
        #expect(bare.shadowOpacity > 0, "the floor lifts like the text marker it replaces")

        let text = CALayer()
        PinCardView.applyPinShadow(to: text, face: .text)
        #expect(bare.shadowOpacity == text.shadowOpacity, "and lifts by exactly as much")
    }

    /// A pin's flight rests flat, whatever its face (#2670, the owner,
    /// 2026-12-02): the map's faces have no shadow, so a flight that cast one
    /// would land it on a face that has none and drop it at the hand-over.
    /// It used to carry its face's own shadow (and once, wrongly, the media
    /// one behind transparent artwork).
    @Test func aPinsFlightRestsFlat() {
        let faces: [(PinCardView.Face, Bool)] = [(.media, false), (.text, false), (.icon, true), (.icon, false)]
        for (face, dressed) in faces {
            let card = PinCardView(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
            card.setFace(face)
            if dressed { card.setIcon((art(), 0)) }
            let layer = CALayer()
            card.applyZoomRestingShadow(to: layer)
            #expect(layer.shadowOpacity == 0, "\(face) (art: \(dressed)) flies with a shadow")
        }
    }

    // MARK: - The blend, which is what a differing-post dismissal rides

    /// The blend moves the icon whether or not it has art: art landing mid-
    /// flight is drawn at the blend's current value.
    @Test func theBlendMovesTheIcon() {
        let card = makeCard(.icon)
        card.setDeparturePicture(UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image {
            UIColor.black.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        })
        card.setBlend(0.5)
        #expect(abs(card.debugIconFace.alpha - 0.5) < 0.001)
        #expect(card.debugTextFace.alpha == 1, "the disc is not in an icon's blend")
    }

    /// The dressed case keeps fading the icon, and the disc stays out of it.
    @Test func aDressedIconFadesItsArtNotItsFloor() {
        let card = makeCard(.icon)
        card.setIcon((art(), 0))
        card.setDeparturePicture(UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image {
            UIColor.black.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        })
        let textFace = card.debugTextFace
        let iconFace = card.debugIconFace

        card.setBlend(0.5)
        #expect(abs(iconFace.alpha - 0.5) < 0.001)
        #expect(textFace.alpha == 1, "the floor is not in the flight when there is art")
    }

    /// Art landing MID-FLIGHT is drawn at the blend's current value.
    @Test func artLandingMidBlendKeepsTheChannel() {
        let card = makeCard(.icon)
        card.setDeparturePicture(UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image {
            UIColor.black.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        })
        card.setBlend(0.5)
        card.setIcon((art(), 0))
        #expect(abs(card.debugIconFace.alpha - 0.5) < 0.001, "the icon takes over the blend at its current value")
    }

    // MARK: - No disc under a dressed icon

    /// A DRESSED ICON WEARS NO GROUND, however its card is posed: one driver
    /// for the disc, `applyFaceVisibility`, which every pose reaches through
    /// `setCornerRadius`. A dressed icon is a mark on the map and nothing else.
    @Test func aDressedIconWearsNoDisc() {
        let card = makeCard(.icon)
        card.setIcon((art(), 0))
        card.setCornerRadius(0)
        #expect(card.debugTextFace.isHidden, "a dressed icon has no ground")
        #expect(card.debugIconFace.alpha == 1, "the mark is already there")
    }

    @Test func aBareIconAppearsWhenItsArtLands() {
        let card = makeCard(.icon)
        #expect(card.alpha == 0, "an icon with no art is not shown")
        #expect(!card.debugTextFaceIsVisible)

        card.setIcon((art(), 0))
        #expect(card.alpha == 1, "and appears the instant art lands")
        #expect(!card.debugTextFaceIsVisible)

        card.setFace(.icon)
        #expect(!card.debugTextFaceIsVisible, "re-facing cannot put the disc back either")
    }

    /// The mark's size is authored, not derived from the window.
    @Test func theMarkKeepsItsAuthoredSizeInAWindow() {
        let window = PinCardView(frame: CGRect(x: 0, y: 0, width: 320, height: 700))
        window.setFace(.icon)
        window.setIcon((art(), 0))
        window.layoutIfNeeded()
        let iconFace = window.debugIconFace
        #expect(iconFace.bounds.width == PinCardView.Face.icon.side,
                "a mark drawn for 44pt must not be blown up to the window")
        #expect(abs(iconFace.center.x - window.bounds.midX) < 0.01)
        #expect(abs(iconFace.center.y - window.bounds.midY) < 0.01)
    }

    /// A video marker's cover IS its preview's first frame.
    ///
    /// The ladder is: the sheet animating, then the sheet's frame zero, then
    /// the wire's cover. The middle rung did not exist, so under Reduce Motion
    /// — or mid-load, or after an eviction — the marker showed a photograph and
    /// then swapped to a clip. Two claims about one post, and the swap is
    /// visible.
    @Test func aPreviewLaysItsOwnFirstFrameUnderneath() {
        let card = makeCard(.media)
        let unrelated = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image {
            UIColor.systemBlue.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        card.imageView.image = unrelated
        card.setPreviewSheet((art(), 0))
        #expect(card.imageView.image !== unrelated,
                "the wire's cover must give way to the preview's own frame zero")
        #expect(card.imageView.image != nil, "and there must still be a cover")
    }

    /// The face still answers the model, not the cache — the property the
    /// cluster's fetch gate depends on.
    @Test func theFaceIsStillAPureFunctionOfTheModel() {
        let card = makeCard(.icon)
        card.setIcon(nil)
        #expect(card.face == .icon)
        card.setIcon((art(), 0))
        #expect(card.face == .icon)
    }

    /// ⚠️ THE COVER IS `.media`'s CONTENT, AND NO OTHER FACE'S.
    ///
    /// Invisible at rest on every face, which is why it went unwritten for so
    /// long: a marker is 44 or 56pt, exactly the size at which its face covers
    /// its card. A card several hundred points across is another matter:
    /// `layoutIconFace` deliberately caps the mark at its authored size, so
    /// everything around the mark is whatever else the card is holding — an
    /// icon post's wire thumbnail included. Filmed (on the text window, until
    /// #3019) as a photograph appearing from nowhere.
    ///
    /// A TEXT face carries the same cover and is saved only by an opaque disc
    /// that happens to fill the window, which is why this asserts all three
    /// faces rather than the one that was filmed.
    @Test func onlyAMediaFaceDrawsTheCover() {
        let cover = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }

        for face in [PinCardView.Face.text, .icon] {
            let card = PinCardView(frame: CGRect(x: 0, y: 0, width: face.side, height: face.side))
            card.setFace(face)
            card.imageView.image = cover
            #expect(card.imageView.isHidden, "a \(face) face drew the post's cover under its own")
        }

        let media = PinCardView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        media.setFace(.media)
        media.imageView.image = cover
        #expect(media.imageView.isHidden == false, "a media face IS its cover")
    }
}
