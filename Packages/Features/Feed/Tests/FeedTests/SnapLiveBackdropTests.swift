import CoreModels
import MediaCore
import MediaCoreFixtures
import MediaPlayback
@testable import PostGrid
import Testing
import UIKit
@testable import Feed

/// Which pages let their blurred band play (`LiveMediaBackdrop`): a single
/// clip framed `.fitBlurred`, on the page the cell says is being watched —
/// and nothing else.
@MainActor
struct SnapLiveBackdropTests {
    @Test func aWatchedFittedClipPlaysItsBand() {
        let card = Self.fittedClip()
        card.setLiveBackdropActive(true)
        #expect(card.debugLiveBackdrop.isRunning)
        card.setLiveBackdropActive(false)
        #expect(!card.debugLiveBackdrop.isRunning)
    }

    /// A neighbour — any page the cell has not activated — stays on the still.
    @Test func aClipThatIsNotWatchedKeepsTheStill() {
        let card = Self.fittedClip()
        #expect(!card.debugLiveBackdrop.isRunning)
        #expect(card.backdropImage != nil)
    }

    /// A photo's band is its photo, blurred, and there is nothing to play.
    @Test func aFittedPhotoNeverPlaysItsBand() {
        let card = SnapMediaCardView()
        card.debugLiveBackdrop.isSuppressedBySystem = { false }
        card.configure(kind: .image)
        card.setImage(Self.image(CGSize(width: 80, height: 100)))
        #expect(card.framing == .fitBlurred)
        card.setLiveBackdropActive(true)
        #expect(!card.debugLiveBackdrop.isRunning)
    }

    /// A tall clip fills: there is no band to play.
    @Test func aFillingClipHasNoBandToPlay() {
        let card = SnapMediaCardView()
        card.debugLiveBackdrop.isSuppressedBySystem = { false }
        card.configure(kind: .video)
        card.setDeclaredAspect(CGSize(width: 9, height: 16))
        card.setPoster(Self.image(CGSize(width: 90, height: 160)))
        #expect(card.framing == .fill)
        card.setLiveBackdropActive(true)
        #expect(!card.debugLiveBackdrop.isRunning)
    }

    /// ⚠️ A FILLING CLIP'S BAND IS THE BAR'S MIRROR (#3012): with a mirror to
    /// feed, the watched clip's band plays — the poster's blur first, then the
    /// clip's frames — while the band behind the picture stays hidden.
    @Test func aFillingClipPlaysItsBandForTheBarsMirror() {
        let card = SnapMediaCardView()
        card.debugLiveBackdrop.isSuppressedBySystem = { false }
        card.configure(kind: .video)
        card.setDeclaredAspect(CGSize(width: 9, height: 16))
        card.setPoster(Self.image(CGSize(width: 90, height: 160)))
        let mirror = UIImageView()
        card.setBarMirror(mirror, area: Self.area)
        #expect(card.framing == .fill)
        #expect(mirror.image != nil, "the mirror has no picture before the clip plays")
        #expect(card.backdropImage == nil, "a filling clip drew a band behind its picture")
        card.setLiveBackdropActive(true)
        #expect(card.debugLiveBackdrop.isRunning)
        card.setLiveBackdropActive(false)
    }

    /// A photo's mirror is its photo, blurred; a picture fitted on black
    /// bands reflects the black, and the bar stands on black.
    @Test func aPhotosMirrorIsTheBlurredPhotoAndBlackBandsReflectNothing() {
        let card = SnapMediaCardView()
        let mirror = UIImageView()
        card.setBarMirror(mirror, area: Self.area)
        card.configure(kind: .image)
        card.setImage(Self.image(CGSize(width: 90, height: 160)))
        #expect(card.framing == .fill)
        #expect(mirror.image != nil, "a filling photo has no mirror")
        card.configure(kind: .image)
        card.setImage(Self.image(CGSize(width: 160, height: 90)))
        #expect(card.framing == .fitBlack)
        #expect(mirror.image == nil, "black bands reflected a picture")
    }

    /// ⚠️ TWO STRENGTHS (#3228): the reflection of a picture that fills the page
    /// is light, 12 pt on screen; a fitted picture's keeps the strong blur of the
    /// band it carries on. The clip's frames are blurred as its still is.
    @Test func aFillingPicturesReflectionIsLightAndAFittedOnesIsTheBands() throws {
        let light = MediaBackdrop.Strength.reflection(filling: Self.area)
        for (size, strength) in [(CGSize(width: 90, height: 160), light), (CGSize(width: 160, height: 200), .band)] {
            let card = SnapMediaCardView(), mirror = UIImageView()
            card.configure(kind: .image)
            card.setImage(Self.image(size))
            card.setBarMirror(mirror, area: Self.area)
            #expect(mirror.image?.size == MediaBackdrop.reducedSize(for: size, strength), "\(size)")
            #expect(card.debugLiveBackdrop.strength == strength, "\(size)")
        }
    }

    /// Reduce Motion or Low Power: the still, whatever the cell says.
    @Test func reducedMotionKeepsTheStill() {
        let card = Self.fittedClip(suppressed: true)
        card.setLiveBackdropActive(true)
        #expect(!card.debugLiveBackdrop.isRunning)
    }

    /// Recycled for a new post, a card's band is that post's still again, and
    /// stops following the old clip until its page is watched.
    @Test func aRecycledCardStopsAndGoesBackToTheStill() {
        let card = Self.fittedClip()
        card.setLiveBackdropActive(true)
        card.configure(kind: .image)
        #expect(!card.debugLiveBackdrop.isRunning)
        #expect(!card.debugLiveBackdrop.isShowingLive)
        card.setLiveBackdropActive(false)
    }

    /// ⚠️ THE CARD IS THE SOURCE, NOT THE SURFACE. A surface that has left the
    /// card — donated to a hero flight — is not this page's to sample, even
    /// though it is in a window and drawing.
    @Test func aSurfaceThatLeftTheCardIsNotSampled() {
        let card = Self.fittedClip()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = false
        window.addSubview(card)
        let surface = card.renderView
        surface.removeFromSuperview()
        window.addSubview(surface)
        #expect(!card.isShowingLiveFrames)
    }

    /// ⚠️ THE BAND FOLLOWS THE CARD'S SURFACE, WHICHEVER IT IS. It is that
    /// surface's frame companion — the renderer hands it each frame ahead and
    /// tells it when the frame goes on screen — and a landing re-points the
    /// card at the flight's surface: the band must move with it, and leave the
    /// surface it replaced.
    @Test func theBandIsTheCompanionOfWhicheverSurfaceTheCardDrawsWith() {
        let card = Self.fittedClip()
        let first = card.renderView
        #expect(first.frameCompanion === card.debugLiveBackdrop)
        let landed = VideoRenderView()
        card.restoreRenderView(landed)
        #expect(card.renderView === landed)
        #expect(landed.frameCompanion === card.debugLiveBackdrop)
        #expect(first.frameCompanion == nil)
    }

    /// A band that is running asks for frames ahead only while its card's
    /// surface is drawing in a window — never for a card nobody can see.
    @Test func aBandAsksForFramesOnlyWhileItsCardIsOnScreen() {
        let card = Self.fittedClip()
        card.setLiveBackdropActive(true)
        #expect(card.debugLiveBackdrop.isRunning)
        #expect(!card.debugLiveBackdrop.wantsFramesAhead, "a card outside a window asked for frames")
        card.setLiveBackdropActive(false)
    }

    /// ⚠️ A COLLECTION'S PLAYING CLIP FEEDS ITS MIRROR LIVE (#3012): kept on
    /// the page's still, the bar under a clip page read the frame the viewer
    /// arrived on, far brighter than the clip once it played on (filmed by
    /// the owner, 2026-12-19). A photo page keeps its still.
    @Test func aCollectionsWatchedClipPageFeedsTheBarsMirrorLive() {
        let mirror = UIImageView()
        let clipFirst = Self.collection(firstPageIsClip: true, mirror: mirror)
        clipFirst.setLiveBackdropActive(true)
        #expect(clipFirst.renderView === clipFirst.currentPageSurface, "the watched page does not host the card's surface")
        #expect(clipFirst.collectionClipFeedsMirror)
        #expect(clipFirst.debugLiveBackdrop.isRunning)
        clipFirst.setLiveBackdropActive(false)
        // ⚠️ A clip page is reflected by its decoded frame, never its
        // thumbnail (lighter than the clip, filmed 2026-12-19): before its
        // first frame there is nothing to reflect.
        #expect(clipFirst.collectionMirrorStill == nil, "a clip page reflected its thumbnail")
        #expect(clipFirst.collectionPageCovers.first.map { $0 == nil } == true)

        let photoFirst = Self.collection(firstPageIsClip: false, mirror: mirror)
        photoFirst.setLiveBackdropActive(true)
        #expect(!photoFirst.collectionClipFeedsMirror)
        #expect(!photoFirst.debugLiveBackdrop.isRunning)
    }

    private static let area = CGSize(width: 440, height: 860)

    /// A collection, its first page hosting the watched surface, its bar's
    /// mirror attached. The caller holds the mirror: the band holds it weakly,
    /// as the bar's ground owns it in the app.
    private static func collection(firstPageIsClip: Bool, mirror: UIImageView) -> SnapMediaCardView {
        let card = SnapMediaCardView()
        card.debugLiveBackdrop.isSuppressedBySystem = { false }
        card.configure(kind: firstPageIsClip ? .video : .image)
        let clip = URL(string: "mock://video/clip-0")
        let pages = [
            GalleryPost.MediaPage(thumbnailURL: URL(string: "mock://thumb-0"), videoURL: firstPageIsClip ? clip : nil),
            GalleryPost.MediaPage(thumbnailURL: URL(string: "mock://thumb-1"), videoURL: nil),
        ]
        card.showCollection(pages, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        card.setBarMirror(mirror, area: Self.area)
        card.hostRenderViewOnCurrentPage()
        return card
    }

    private static func fittedClip(suppressed: Bool = false) -> SnapMediaCardView {
        let card = SnapMediaCardView()
        card.debugLiveBackdrop.isSuppressedBySystem = { suppressed }
        card.configure(kind: .video)
        card.setDeclaredAspect(CGSize(width: 4, height: 5))
        card.setPoster(Self.image(CGSize(width: 80, height: 100)))
        #expect(card.framing == .fitBlurred)
        return card
    }

    private static func image(_ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
