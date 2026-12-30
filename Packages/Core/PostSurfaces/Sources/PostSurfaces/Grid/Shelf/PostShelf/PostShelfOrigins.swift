import CoreModels
import MediaCore
import PostGrid
import UIKit

/// How a shelf's cards describe themselves to the shared flight
/// (`presentSnapFeedHero`) — built by the SHELF (`PostShelfSection.open`,
/// #1271), never by a host: the place page and the hashtag page's lead row
/// get the same origin from the same place (For You's rows did too, until
/// #2453).
///
/// See `RowOrigins` for the rule every row origin keeps: a close stages the
/// page before it measures the row. A text card opens with the stack's own
/// push (#3019).
@MainActor
public enum PostShelfOrigins {
    /// A shelf's card: the shelf's posts from it on, flown out of the card — a
    /// list row's media flight (`.listMedia`, the card's own corner), wearing
    /// the card's caption as furniture that fades as it grows.
    ///
    /// `thawsOnLanding` true pins the page only for the close and hands it
    /// back as it lands (For You's arrangement, until #2453). A PUSHED host (the hashtag
    /// page's lead row, #924) passes false: it pins from the tap
    /// (`PostGridPageView.openHoldingStill`) and hands the inset back in its own
    /// `viewDidAppear`, because both landings here can come while that screen
    /// is still under the depth recede — a grab reveals its source before the
    /// recede is reset — and a thaw then re-bases the list on the scaled
    /// frame's inset: the page dropped 22pt as the card landed.
    static public func card(
        _ tapped: GalleryPost,
        stream: [GalleryPost],
        shelf: PostShelfSection,
        page: PostGridPageView,
        host: UIView,
        thawsOnLanding: Bool = true,
        closeStaged: @escaping () -> Void = {}
    ) -> SnapFeedHeroOrigin {
        let id = tapped.id
        let hasMedia = tapped.kind != .text
        let cover = shelf.cardCover(for: id)
        // Every card in the row is the same size, so the one measured at the
        // tap stands in for a close that finds the card out of its row.
        let tappedSize = shelf.cardFrame(for: id, in: shelf)?.size
        return SnapFeedHeroOrigin(
            // With their live counts (#896): the flight's card draws the
            // number the card it leaves draws.
            post: shelf.livePost(tapped),
            stream: stream.map(shelf.livePost),
            hasHero: hasMedia && shelf.cardFrame(for: id, in: host) != nil,
            cover: cover,
            style: .listMedia,
            frame: { [weak shelf] space in shelf?.cardFrame(for: id, in: space) },
            isOnScreen: { [weak shelf] in shelf?.isCardOnScreen(id) ?? false },
            setConcealed: { [weak shelf, weak page] concealed in
                shelf?.setCardConcealed(concealed, for: id)
                if !concealed, thawsOnLanding { page?.endHeroFreeze() }
            },
            // The card takes off PLAYING, joining its own surface.
            donateLiveMedia: { [weak shelf] in shelf?.liveCardSurface(for: id) },
            depthView: { [weak page] in page },
            // A close hands the page's playback to the card before the flight
            // card goes, and waits for it to draw — no thumbnail between the
            // two (`PostShelfSection.adoptLandingPlayback`).
            adoptLandingLiveMedia: { [weak shelf] view in shelf?.adoptLandingPlayback(view, for: id) },
            landingMediaIsReady: { [weak shelf] in shelf?.isLandingPlaybackReady(for: id) ?? true },
            // A close from another post comes home to this card with the
            // card's OWN clip, parked at the tap (#923) — never the page's.
            returnLiveMedia: { [weak shelf] in shelf?.returnCardSurface(for: id) },
            pauseReturnLiveMedia: { [weak shelf] in shelf?.pauseReturnPlayback(for: id) },
            // Wrapped at the card's own size, and only ever posed after — see
            // `PostCardCaptionOverlay`. A media card's: a text card never
            // flies.
            restingOverlay: hasMedia ? { [weak shelf] in
                let size = shelf.flatMap { $0.cardFrame(for: id, in: $0)?.size } ?? tappedSize
                return PostShelfMediaCardCell.makeOverlay(
                    for: shelf?.drawnPost(tapped) ?? tapped, restingSize: size, imagePipeline: shelf?.imagePipeline,
                    viewerStake: shelf?.cardStake(for: tapped) ?? 0
                )
            } : nil,
            willStageDismissal: { [weak shelf, weak page] in
                RowOrigins.stageClose(page: page, then: closeStaged) { shelf?.bringCardIntoView(id) }
            }
        )
    }
}

extension PostShelfSection {
    /// `post` with its live like count (#896), as a seeded feed wants it.
    func livePost(_ post: GalleryPost) -> GalleryPost {
        staking?.liveCopy(of: post) ?? post
    }

    /// `post` with the number its card draws (#896, #3216) — for a card's
    /// flight, its stand-ins, its resting overlay and its lifted preview, a
    /// reaction made in the feed included.
    func drawnPost(_ post: GalleryPost) -> GalleryPost {
        staking?.drawnCopy(of: post) ?? post
    }
}
