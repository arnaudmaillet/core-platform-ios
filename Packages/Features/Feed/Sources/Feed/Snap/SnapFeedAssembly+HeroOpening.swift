import CoreModels
import CoreNavigation
import FeedInterface
import LaunchArguments
import PostGrid
import PostSurfaces
import Transitions
import UIKit

extension SnapFeedAssembly {
    public func presentSnapFeedHero(
        postIDs: [PostID],
        from presenter: UIViewController,
        origin: SnapFeedHeroOrigin
    ) {
        guard !postIDs.isEmpty, let nav = presenter.navigationController else { return }
        // ⚠️ ONE OPENING AT A TIME. For You and the post list guard their own
        // taps; the screens that open through here (a profile, the place page,
        // Discover, search) did not, so a double tap pushed two feeds, and the
        // second captured the first flight as the delegate to restore.
        guard FeedFeatureBuilder.canOpen(from: presenter, on: nav) else { return }
        let destination = makeSnapFeedViewController(
            postIDs: postIDs, ownsInteractiveDismissal: true, continuation: origin.continuation
        )
        // Hand over the projection the origin is already showing, on BOTH
        // presentations. The flight used to hide the cost of not doing this —
        // the card carries the tile's own pixels, so the destination behind it
        // could be empty for the length of the animation and nobody saw it —
        // which is why this was only ever noticed on the plain push below.
        (destination as? SnapFeedViewController)
            .map { $0.seedProjection(SnapFeedViewController.keepingOpeningKind(GalleryPostProjection.seedModels(from: origin.stream))) }
        // The collection's page the source is showing, and the source
        // following the post's carousel back — the same pair For You's own
        // list handed its feed (until #2453).
        if let feed = destination as? SnapFeedViewController {
            if let page = origin.mediaPage { feed.openMediaPage(page, for: origin.post.id) }
            if let follow = origin.followMediaPage { feed.onMediaPageChanged = follow }
        }
        // ⚠️ OPENED BY ITS COMMENT COUNT — the thread comes up with the page.
        //
        // Handed over as a page instruction rather than acted on at the tap, so
        // the destination spends the engagement's layout when it is ready to.
        // The reveal point is the rect the flight is about to fly, so the
        // thread is revealed OUT of the photograph rather than arriving over
        // it. Same shape as For You's own chip.
        if origin.opensComments {
            (destination as? SnapFeedViewController)?.openComments(
                for: origin.post.id, revealingFrom: origin.frame(presenter.view)
            )
        }
        // The snap feed is the only thing this builds, and it conforms — but
        // the factory is typed `UIViewController` for callers who do not care.
        //
        // ⚠️ `hasHero` is asked FIRST, and it is not the same question as
        // whether the cast succeeds. A text-only post has no media surface at
        // either end of a flight, so there is nothing to fly even though the
        // destination is perfectly flyable. Both answers land on the same feed;
        // only the way in differs, which is the right thing to degrade.
        //
        // Historically this method had no such branch: an origin with no hero
        // was flown anyway (from a rect it had to invent), and a destination
        // that failed the cast was silently dropped on the floor — the tap did
        // nothing at all. Neither is a presentation.
        // Reduce Motion: the stack's own push, no flight (`HeroMotionPolicy`)
        // — words included, which fly through the hero otherwise (#2985,
        // #2988). An origin with nothing on screen to fly from pushes too.
        guard origin.hasHero, !HeroMotionPolicy.prefersNativePush,
              let flyable = destination as? any ZoomTransitionDestination else {
            pushWithoutFlight(destination, on: nav, opening: origin.post.kind == .text ? .text : .media)
            return
        }
        // The feed is a pager and this origin lands where it took off, so the
        // one thing the source cannot work out for itself is what the viewer is
        // leaving — asked of the feed, at staging, never captured here.
        let source = ExternalHeroZoomSource(
            origin: origin,
            settle: { [weak destination] in
                let feed = destination as? any SnapFeedSettleReporting
                return (id: feed?.settledPostID, cover: feed?.settledCoverImage, page: feed?.settledMediaPage)
            },
            // Where the page draws the post's card, for a row's words (#2985).
            wordsPageEnd: { [weak destination] in (destination as? SnapFeedViewController)?.wordsPageEnd() }
        )
        // ⚠️ THE SESSION OWNS THE FLIGHT'S LIFE (`HeroPushSession`): this
        // builder is a struct and cannot hold it, so the session keeps itself
        // alive until it closes, leases the stack's delegate slot (SAVED, not
        // assumed nil — a profile owns the slot through its own slide dismissal
        // before it pushes anything, and restoring nil orphaned it), and runs
        // ONE close-out for a return AND a reversed push. The reversed push
        // used to restore the dock and nothing else, leaking the whole flight.
        let session = HeroPushSession(
            source: source, destination: flyable, on: nav, retainsItself: true
        )
        let transition = session.controller
        // The pushed feed owns its dismissal grab, exactly as it does when the
        // For You grid opens it — otherwise the stack's edge gesture and the
        // flight's own grab both try to drive one pop.
        (destination as? SnapFeedViewController)?.zoomOwnsInteractiveDismissal = true

        session.onClose = { [weak nav] _ in
            origin.setConcealed(false)
            // A BACKSTOP for the dock — the close's commit has normally shown
            // it already (below). Through UIKit, never an alpha.
            Self.restoreTabBar(on: nav)
        }
        // An abandoned grab leaves the post up — and never raised the dock,
        // which waits for a COMMITTED release, so there is nothing to undo.
        // ⚠️ BOTH AXES GO HOME TO THE TILE, including for a post opened from
        // the PLACE PAGE.
        //
        // That page used to split them: the vertical grab flew home while the
        // horizontal one ESCAPED past the gallery to the map, on the reading
        // that a rightward swipe is the platform's back gesture and the map is
        // where the flow began. It read as a level being skipped. A post opened
        // from a place belongs to that place, so both ways out of it land
        // there, and leaving the place for the map is the place's own gesture
        // to offer (`installMapReturnIfTop`) — one screen, one level, each
        // time.
        //
        // What went with the split: the escape's slide, the stack surgery that
        // dropped the gallery mid-gesture and re-inserted it on a cancel, and
        // the `setDismissSource` registration that pointed a pop at a marker.
        // A gesture that no longer crosses two levels needs none of it.
        // THE GRAB. Without it this push had no dismissal gesture at all:
        // claiming `zoomOwnsInteractiveDismissal` above tells the stack's
        // native edge-swipe to stay out of the way, which is correct only
        // because the flight attaches its own — and a claim with nothing
        // behind it leaves the screen unswipeable. Accessing `view` loads it
        // so the pan has something to attach to.
        transition.attachInteractiveDismissal(
            to: destination.view, axes: [.horizontal, .vertical]
        ) { [weak nav, weak transition, weak session, weak destination] in
            // Taken back for the grab when something else held the stack's slot.
            if let transition, let nav, session?.holdsDelegateSlot == false {
                NavigationDelegateHub.of(nav).lease(transition)
            }
            // ⚠️ NOTHING ABOUT THE DOCK HERE any more. Grab-begin used to put
            // the bar's state back at alpha 0 and the landing showed it. The
            // feed brings it back itself, through UIKit, once its close is
            // committed — see `SnapFeedViewController.revealDockForClose`.
            // The post is what leaves (#1144), never whatever is on top.
            destination?.closeScreen(whenBusy: .drop)
        }
        #if DEBUG
        // `-zoom-live-log`: the grab is invisible until a finger arrives, and
        // the simulator has none — so this is the only way a scripted run can
        // tell "attached" from "claimed ownership and attached nothing", which
        // is what left profile-opened posts unswipeable.
        if LaunchArgument.zoomLiveLog.isPassed() {
            let pans = destination.view.gestureRecognizers?
                .filter { $0 is UIPanGestureRecognizer }.count ?? 0
            print("[hero] pushed with dismissal grab: pans=\(pans)")
        }
        #endif
        #if DEBUG
        // `-hero-demo-grab [delay]`: dismiss the pushed post by grab once it
        // lands, so a scripted run can see the surface UNDERNEATH in its
        // returned state. The reveal that runs while the post covers it is
        // only observable there. A longer delay lets `-snap-start-index` page
        // the reader first: a close onto another kind (#2987).
        if LaunchArgument.heroDemoGrab.isPassed() {
            let delay = LaunchArgument.heroDemoGrab.doubleValue() ?? 1.5
            transition.onDestinationShown = { [weak transition] in
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    transition?.debugScriptedGrab()
                }
            }
        }
        #endif
        // ⚠️ Hidden BY HAND, not with `hidesBottomBarWhenPushed`.
        //
        // The feed reached for that flag twice and measured the same defect both
        // times — most recently on the plain percent driver this path also uses:
        // its bottom-bar choreography does not scrub with a custom interactive
        // pop, so the bar arrives fully rendered at pop-begin and stands over the
        // post for the whole length of a grab. See `FeedFlowCoordinator.push`,
        // which hides on the push and restores on the completed pop; this is the
        // same cure for the same push, arriving from a profile instead of a pin.
        //
        // Nothing else was hiding it here: `syncTabBarVisibility` runs on tab
        // selection, never on a push, and this push replaces the navigation
        // delegate with the flight — so the shell hears nothing either.
        //
        // ⚠️ AFTER THE PUSH'S FIRST FRAME (#2126): the hide's own work was 7–10
        // ms of the tap's turn, ahead of the card's first movement. Asked
        // here, before the push changes the top; done once the turn's commit
        // is out, and only while this feed is still the one on top.
        #if DEBUG
        // `-tabbar-flag`: the A/B this decision rests on. Swaps the hand-managed
        // hide for `hidesBottomBarWhenPushed`, so the two can be filmed against
        // each other on the same grab rather than argued about.
        let usesFlag = LaunchArgument.tabbarFlag.isPassed()
        if usesFlag { destination.hidesBottomBarWhenPushed = true }
        let hidesBar = !usesFlag && !nav.flagHidesAppTabBar(at: nav.topViewController)
        #else
        // ⚠️ NOT UNDER `hidesBottomBarWhenPushed` (#769): a profile over a
        // conversation has handed the bar to UIKit already, and an explicit
        // hide there outlived the pops (`flagHidesAppTabBar`).
        let hidesBar = !nav.flagHidesAppTabBar(at: nav.topViewController)
        #endif
        session.takeDelegateSlot()
        // No `session.prepareDestination()`: this feed is built fresh on every
        // tap, so the pre-paid layout would be a cold one paid between the
        // finger lifting and the flight starting — the map measured that as a
        // pause before the animation (see `MapsViewController`). Only a REUSED
        // destination (For You's) gains from it.
        // ⚠️ THE STACK SETTLED FIRST: a push in the same turn as one that has
        // not been laid out yet (a screen pushed without animation, a host
        // just presented) is dropped by UIKit. The bar's hide used to settle
        // the stack by the way, before it moved after the push (#2126). On a
        // settled stack this lays nothing out.
        nav.view.layoutIfNeeded()
        nav.pushViewController(destination, animated: true)
        if hidesBar {
            nav.tabBarController?.hideTabBarNativelyAfterCommit { [weak nav, weak destination] in
                destination != nil && nav?.topViewController === destination
            }
        }
    }
}
