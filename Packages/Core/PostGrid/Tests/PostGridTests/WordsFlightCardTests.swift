import CoreModels
import DesignSystem
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import Transitions
import UIKit
@testable import PostGrid

/// A list row's words flying as the hero's live content (#2985): the row's
/// own component, laid out once, posed by origin and scale only, and each
/// end's cut a part that fades against nothing — never two runs of words.
@MainActor
struct WordsFlightCardTests {
    private static let longCaption = Array(
        repeating: "words that run on and on across the row", count: 12
    ).joined(separator: " ")
    private let width: CGFloat = 394
    private let tileWindow = CGSize(width: 402, height: 190)
    private let page = CGSize(width: 402, height: 874)

    private func post(caption: String = longCaption) -> GalleryPost {
        var post = GalleryPost(
            id: PostID("text-1"), kind: .text, isRepost: false, thumbnailURL: nil,
            caption: caption, publishedAtMS: 0,
            authorID: ProfileID("prof-1"), authorName: "Ada Lovelace", authorHandle: "ada"
        )
        // Counts, so the closing line is drawn: the foot that rides the cut.
        post.reactionCount = 12
        post.commentCount = 3
        return post
    }

    private func twin(
        caption: String = longCaption, tileLines: Int? = 4, pageLines: Int? = nil, onScreen: Bool = true
    ) -> PostGridWordsFlightCard {
        PostGridWordsFlightCard(
            post: post(caption: caption), width: width,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), scenery: PostGridRowScenery(),
            tile: .init(
                origin: CGPoint(x: 4, y: 5), windowSize: tileWindow, captionLines: tileLines, revealTitle: "Show more"
            ),
            page: .init(
                origin: CGPoint(x: 4, y: 116), windowSize: page, captionLines: pageLines, revealTitle: "See more"
            ),
            pageCardIsOnScreen: onScreen
        )
    }

    /// The twin in a window, as the flight's page window holds it.
    private func inWindow(_ twin: PostGridWordsFlightCard, ground: UIColor = .systemTeal) -> UIView {
        let window = UIView(frame: CGRect(origin: .zero, size: tileWindow))
        window.backgroundColor = ground
        window.addSubview(twin)
        twin.zoomCardDidEnterPageWindow()
        return window
    }

    private func pose(_ twin: PostGridWordsFlightCard, at share: CGFloat, window: CGSize) {
        let pose = ZoomContentPose(relation: twin.zoomContentRelation, tileShare: share, windowSize: window)
        twin.applyZoomContentPose(pose)
    }

    // MARK: - The relation

    /// The row and the page's card are one component on one column: the same
    /// layout. A card scrolled out of the page shares nothing the eye can
    /// follow, so the words fade through the ground instead.
    @Test func theTwinSharesItsLayoutWithAPageCardOnScreen() {
        #expect(twin().zoomContentRelation == .sameLayout)
        #expect(twin(onScreen: false).zoomContentRelation == .differentLayout)
    }

    // MARK: - No layout pass in the air

    /// ⚠️ #255: the twin is laid out once, and the flight only moves it — its
    /// origin on each end's place in the window, its scale with a held
    /// window — never resizing it.
    @Test func theTwinIsPosedByOriginAndScaleNeverResized() {
        let twin = twin()
        let window = inWindow(twin)
        let laidOut = twin.bounds.size
        #expect(laidOut.width == width && laidOut.height > 0)

        window.bounds.size = tileWindow
        twin.setZoomContentBlend(1)
        #expect(close(twin.frame.origin, CGPoint(x: 4, y: 5)), "not on the row's place: \(twin.frame)")
        #expect(close(twin.frame.size, laidOut))

        window.bounds.size = page
        twin.setZoomContentBlend(0)
        #expect(close(twin.frame.origin, CGPoint(x: 4, y: 116)), "not on the card's place: \(twin.frame)")
        #expect(close(twin.frame.size, laidOut))

        // A held page, at half its size: the twin is the page's card, halved.
        window.bounds.size = CGSize(width: page.width / 2, height: page.height / 2)
        twin.setZoomContentBlend(0)
        #expect(close(twin.frame.origin, CGPoint(x: 2, y: 58)), "the card left the held page: \(twin.frame)")
        #expect(close(twin.frame.size, CGSize(width: laidOut.width / 2, height: laidOut.height / 2)))
        #expect(twin.bounds.size == laidOut, "the flight resized the words")
    }

    // MARK: - The cut, against nothing

    /// ⚠️ NEVER TWO TEXTS (the owner, 2026-12-16): the list's "… Show more"
    /// fades out first, over the words it hides; only then does its ground
    /// go and the words come in. At no point of the flight are the hidden
    /// words drawn while the affordance is.
    @Test func theListsCutFadesOutBeforeTheWordsItHidCome() throws {
        let twin = twin()
        _ = inWindow(twin)
        try #require(twin.debugCuts.count == 1, "a five-line caption under a four-line cap has one cut")
        for step in 0...100 {
            let share = CGFloat(step) / 100
            pose(twin, at: share, window: tileWindow)
            let cut = twin.debugCuts[0]
            #expect(!(cut.affordance > 0 && cut.ground < 1), "at \(share): Show more over words it hides")
        }
        pose(twin, at: 1, window: tileWindow)
        #expect(twin.debugCuts[0].affordance == 1 && twin.debugCuts[0].ground == 1, "the tile end is not the row")
        pose(twin, at: 0, window: page)
        #expect(twin.debugCuts[0].affordance == 0 && twin.debugCuts[0].ground == 0, "the page end hides the words")
    }

    /// Both ends cap (the page folds at "… See more", #2844): what the page
    /// hides past its fold stays hidden at both ends, and its affordance
    /// comes in only at the page's end.
    @Test func thePagesFoldStaysOverWhatNeitherEndShows() throws {
        let twin = twin(tileLines: 4, pageLines: 7)
        _ = inWindow(twin)
        try #require(twin.debugCuts.count == 2)
        for step in 0...100 {
            let share = CGFloat(step) / 100
            pose(twin, at: share, window: tileWindow)
            let (list, fold) = (twin.debugCuts[0], twin.debugCuts[1])
            #expect(fold.ground == 1, "at \(share): words past the fold showed")
            #expect(!(list.affordance > 0 && fold.affordance > 0), "at \(share): two affordances at once")
            #expect(!(list.affordance > 0 && list.ground < 1), "at \(share): Show more over words it hides")
        }
        pose(twin, at: 0, window: page)
        #expect(twin.debugCuts[1].affordance == 1, "the page's See more never came")
    }

    /// The cut wears the window's ground: the words it hides are under the
    /// very colour around them.
    @Test func theCutWearsTheWindowsGround() {
        let twin = twin()
        _ = inWindow(twin, ground: .systemOrange)
        #expect(twin.debugCutGround == .systemOrange)
    }

    /// A caption that fits its cap has nothing to cut.
    @Test func aShortCaptionHasNoCut() {
        let twin = twin(caption: "a short note")
        #expect(twin.debugCuts.isEmpty)
        #expect(twin.zoomContentRelation == .sameLayout)
    }

    /// The closing line rides each end's cut: lifted under the row's fourth
    /// line at the tile, under the whole post at the page.
    @Test func theFootRidesEachEndsCut() throws {
        let twin = twin()
        let window = inWindow(twin)
        twin.setZoomContentBlend(1)
        let lift = try #require(twin.debugFootLift)
        #expect(lift < 0, "the foot stood under the whole post at the row's end")
        twin.setZoomContentBlend(0)
        #expect(twin.debugFootLift == 0)
        withExtendedLifetime(window) {}
    }

    private func close(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
        abs(lhs.x - rhs.x) < 0.5 && abs(lhs.y - rhs.y) < 0.5
    }

    private func close(_ lhs: CGSize, _ rhs: CGSize) -> Bool {
        abs(lhs.width - rhs.width) < 0.5 && abs(lhs.height - rhs.height) < 0.5
    }
}
