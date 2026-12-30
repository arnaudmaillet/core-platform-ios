import CoreModels
import CoreNavigation
import FeedInterface
import LaunchArguments
import PostGrid
import Transitions
import UIKit

extension SnapFeedAssembly {
    /// The plain push, for a caller with no origin to describe.
    ///
    /// `presentSnapFeedHero` reaches the same place when its origin reports
    /// `hasHero == false`, and that is the right shape for a surface that HAS
    /// an origin (a grid tile knows its post, its pixels and its rect). A Maps
    /// text pin has none of that — a symbol on a circle is not a cover, and the
    /// pin carries ids rather than models — so it says so directly instead of
    /// filling a hero origin with fields the plain branch never reads.
    ///
    /// One line of body, and it is the point: everything that makes this push
    /// survivable (the dismissal, its retainer, the tab bar) is in
    /// `pushWithoutFlight`, and a second surface reaching for a bare
    /// `pushViewController` is exactly the regression `PlainPushDismissalTests`
    /// guards.
    public func pushSnapFeed(postIDs: [PostID], from presenter: UIViewController) {
        pushSnapFeed(postIDs: postIDs, from: presenter, sourceIsComplete: false)
    }

    public func pushSnapFeed(postIDs: [PostID], from presenter: UIViewController, sourceIsComplete: Bool) {
        pushSnapFeed(postIDs: postIDs, from: presenter, sourceIsComplete: sourceIsComplete, beneath: nil)
    }

    public func pushSnapFeed(
        postIDs: [PostID], from presenter: UIViewController, sourceIsComplete: Bool,
        beneath: ((UIViewController) -> UIViewController)?
    ) {
        pushSnapFeed(postIDs: postIDs, from: presenter, sourceIsComplete: sourceIsComplete, beneath: beneath, opening: nil)
    }

    /// `opening`: what the first page will be, for the floor a cold open
    /// slides in on (#2723, `groundColdOpening`).
    public func pushSnapFeed(
        postIDs: [PostID], from presenter: UIViewController, sourceIsComplete: Bool,
        beneath: ((UIViewController) -> UIViewController)?, opening: SnapFeedOpeningPage?
    ) {
        pushSnapFeed(
            postIDs: postIDs, from: presenter, sourceIsComplete: sourceIsComplete, beneath: beneath, opening: opening,
            newCommenters: nil
        )
    }

    /// `newCommenters`: a followed post's grouped notification (#2715) — its
    /// text page opens on Recent at the first comment the viewer hasn't seen
    /// (`PostDetailViewController.landOnUnseenComments`).
    public func pushSnapFeed(
        postIDs: [PostID], from presenter: UIViewController, sourceIsComplete: Bool,
        beneath: ((UIViewController) -> UIViewController)?, opening: SnapFeedOpeningPage?, newCommenters: Int?
    ) {
        guard let head = postIDs.first, let nav = presenter.navigationController else { return }
        let feed = makeSnapFeedViewController(postIDs: postIDs, ownsInteractiveDismissal: true, sourceIsComplete: sourceIsComplete)
        if let newCommenters { (feed as? SnapFeedViewController)?.openingRequests.landOnUnseenComments(newCommenters, for: head) }
        pushWithoutFlight(feed, on: nav, opening: opening, beneath: beneath)
    }

    /// The map's reader, pushed (#2926): `makeSnapFeedViewController(postIDs:onward:)`.
    public func pushSnapFeed(
        postIDs: [PostID], from presenter: UIViewController, onward: SnapFeedOnward, opening: SnapFeedOpeningPage?
    ) {
        guard !postIDs.isEmpty, let nav = presenter.navigationController else { return }
        let feed = makeSnapFeedViewController(postIDs: postIDs, onward: onward)
        pushWithoutFlight(feed, on: nav, opening: opening)
    }

    /// Pushes the feed with no flight, and gives it a way back by hand.
    ///
    /// The presentation a post with nothing to fly gets: a native push, plus a
    /// full-surface rightward swipe that scrubs the pop 1:1 and releases on the
    /// same contract every other dismissal in this app uses. Deliberately the
    /// SAME shape For You's text branch had (the tab is gone since #2453),
    /// because a viewer opening the same text post from two surfaces is looking
    /// at one screen and must get one set of gestures — and since #3019 it is
    /// how EVERY text post opens, from every surface: UIKit's push, the pop.
    ///
    /// ⚠️ Claiming ownership and attaching the swipe are ONE act, never two.
    /// `zoomOwnsInteractiveDismissal` tells `NativePopPolicy` to refuse the
    /// stack's native edge pop — correct only because something else is about
    /// to drive the dismissal. The whole defect this method exists to fix was a
    /// push that inherited the claim (it is the type's default) and attached
    /// nothing: a screen that refused every horizontal drag, edge or surface,
    /// leaving the back chevron as the only way out.
    func pushWithoutFlight(
        _ destination: UIViewController,
        on nav: UINavigationController,
        opening: SnapFeedOpeningPage? = nil,
        beneath: ((UIViewController) -> UIViewController)? = nil
    ) {
        (destination as? SnapFeedViewController)?.zoomOwnsInteractiveDismissal = true
        (destination as? SnapFeedViewController)?.flight.sourceTakesWords = false

        // This builder is a struct and `UINavigationController.delegate` is
        // weak, so nothing here would otherwise keep the dismissal alive to see
        // the swipe. The retainer does; the dismissal's own completion clears
        // it, so the cycle lasts exactly as long as the screen does — the same
        // bargain `HeroTransitionRetainer` strikes for the flight.
        let retainer = SlideDismissalRetainer()
        let dismissal = InteractiveSlideDismissal()
        retainer.dismissal = dismissal
        // Accessing `view` loads it so the pan has something to attach to.
        dismissal.attach(to: destination, axes: [.horizontal, .vertical])
        dismissal.onFeedPopped = { nav in
            // Completed pops only — swipe or back button. A cancelled swipe
            // reports nothing here, which is exactly right: the feed is staying
            // up and the bar must stay down.
            Self.restoreTabBar(on: nav)
            retainer.dismissal = nil
        }
        // SAVED, not clobbered — `install` captures whatever owned the stack
        // before this screen and hands it back on teardown. A pushed profile
        // owns it (its own `InteractiveSlideDismissal` for the profile's
        // dismissal), and that has to survive this push intact.
        dismissal.install(on: nav)

        // The dock comes back with the close — through UIKit, once it is
        // committed — and the FEED does that itself, for every way of leaving
        // (`SnapFeedViewController.revealDockForClose`). What stays here is
        // the backstop (`onFeedPopped`).
        //
        // Hidden BY HAND, through UIKit, for the same reason the flight path
        // states at length: `hidesBottomBarWhenPushed`'s choreography does not
        // scrub with a custom interactive pop, and this screen has one.
        //
        // ⚠️ Not under `hidesBottomBarWhenPushed` (#769, `flagHidesAppTabBar`).
        if !nav.flagHidesAppTabBar(at: nav.topViewController) {
            nav.tabBarController?.hideTabBarNatively()
        }

        // ⚠️ A NATIVE PUSH CLOSES WITH THE NATIVE POP (#2015, the owner: "a
        // screen closes the way it opened"), whatever page is on screen by
        // then. The feed is a pager: page onto a photograph and its post
        // reports `.hero`, and the slide would forward the chevron's pop to
        // the delegate it displaced. Nothing here builds a flight for this
        // feed, so the answer is nil — UIKit's slide — said explicitly.
        dismissal.heroLandingAcceptsHero = { false }
        // And its vertical closes are PULLS (#2045, #2046): the page lifts
        // under a fixed bar, and a release past the threshold is the same
        // native pop — never a page sliding up or down over the map.
        dismissal.closesByPull = true
        // The floor it slides in on, before the post is known (#2723).
        Self.groundColdOpening(destination, opening: opening)

        // A place page beneath a semantic cluster's feed: the VERTICAL
        // close's landing, slid under the feed at a committed pull — the
        // Case-B restaging recipe, inverted (INSERT instead of drop) — so the
        // plain single pop that follows lands on it. Rightward, the close is
        // the plain slide back to the presenter.
        if let beneath {
            // Built NOW and captured STRONGLY: until a vertical close inserts
            // it, this closure chain is the page's only owner. Hydration
            // starts inside the builder, so the first close lands on cards
            // rather than a skeleton.
            let landing = beneath(destination)
            let staged = dismissal.onWillBeginPop
            dismissal.onWillBeginPop = { [weak nav, weak destination] axis in
                staged?(axis)
                guard axis.landsBeneath, let nav, let destination,
                      !nav.viewControllers.contains(landing),
                      let feedIndex = nav.viewControllers.firstIndex(of: destination)
                else { return }
                // Staged off the stack, under the chrome it is about to wear.
                (landing as? any FeedBeneathLanding)?.stagingChromeTop = nav.navigationBar.frame.maxY
                var stack = nav.viewControllers
                stack.insert(landing, at: feedIndex)
                nav.setViewControllers(stack, animated: false)
                // The removal half, for an abandoned swipe: the page leaves
                // again so the back button and the horizontal close keep
                // their map landing. Both hops are load-bearing — the
                // coordinator exists only once the pop has begun (next
                // turn), and its completion fires inside
                // `completeTransition(false)`'s call stack, where a
                // same-turn `setViewControllers` is silently swallowed
                // (measured on the map's escape; see its cancel closure).
                DispatchQueue.main.async { [weak nav, weak destination] in
                    guard let coordinator = destination?.transitionCoordinator else { return }
                    coordinator.animate(alongsideTransition: nil) { context in
                        guard context.isCancelled else { return }
                        DispatchQueue.main.async { [weak nav, weak destination] in
                            guard let nav, let destination,
                                  nav.topViewController === destination,
                                  nav.viewControllers.contains(landing) else { return }
                            var stack = nav.viewControllers
                            stack.removeAll { $0 === landing }
                            nav.setViewControllers(stack, animated: false)
                        }
                    }
                }
            }
        }
        nav.pushViewController(destination, animated: true)
        #if DEBUG
        // `-zoom-live-log`: the only way a scripted run can tell "attached" from
        // "claimed ownership and attached nothing", which is what the defect
        // looked like from the outside — a screen that renders perfectly and
        // answers no gesture.
        if LaunchArgument.zoomLiveLog.isPassed() {
            let pans = destination.view.gestureRecognizers?
                .filter { $0 is UIPanGestureRecognizer }.count ?? 0
            print("[hero] pushed WITHOUT flight, dismissal pans=\(pans)")
        }
        // `-text-swipe-demo <peak>`: walks the exact begin/update/release path a
        // finger drives, since the simulator injects none. The SAME argument
        // For You's own text branch honours, deliberately — a viewer's thumb
        // does not know which screen opened the post, so neither should the
        // harness that stands in for it.
        //
        // ⚠️ It reports whether the pop is being DRIVEN, not whether the screen
        // went away. With no delegate — or one that does not vend this driver —
        // `popViewController` still pops on UIKit's own animation: the depth
        // changes, the screen leaves, and a harness watching only for that
        // reports success while a real finger would have watched the page jump
        // instead of follow. That distinction is the entire defect.
        let arguments = ProcessInfo.processInfo.arguments
        if let peak = LaunchArgument.textSwipeDemo.doubleValue(in: arguments) {
            // `-zoom-demo-grab-vertical` flips this script to the vertical
            // axis, exactly as it does the zoom demos — the axis a semantic
            // cluster's feed dismisses into its place page on.
            //
            // `-text-swipe-demo-horizontal` overrides it back, for the run that
            // needs BOTH in one process: reach the place page by a vertical
            // dismiss, then leave the post above it sideways. A single
            // process-wide flag cannot say that, which is how this leg went
            // unscripted while the flag was set for the leg before it.
            let axis: ZoomDismissAxis
            if LaunchArgument.textSwipeDemoHorizontal.isPassed(in: arguments) {
                axis = .horizontal
            } else {
                axis = LaunchArgument.zoomDemoGrabVertical.isPassed(in: arguments) ? .vertical : .horizontal
            }
            // Optional second argument: how long to wait. A run that PAGES the
            // feed first has to outlast that paging — a swipe scripted before
            // the pager has settled asks about the post the feed opened on,
            // which is the one case the re-pointing exists for.
            let delay = LaunchArgument.textSwipeDemo.value(at: 2, in: arguments).flatMap(Double.init) ?? 1.5
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                let driven = await dismissal.debugPerformSwipe(
                    peakProgress: CGFloat(peak), axis: axis
                )
                print("[text-swipe] peak=\(peak) axis=\(axis) driven=\(driven)")
            }
        }
        #endif
    }
}

extension SnapFeedAssembly {
    /// ⚠️ THE FLOOR A COLD PLAIN PUSH SLIDES IN ON (#2723).
    ///
    /// A post the app does not hold yet is pushed with no pages, so the screen
    /// slides in on its pre-data floor until the post arrives — black by
    /// default (`SnapFeedViewController.emptyGround`). Right before a media
    /// page; before a text page it was ~130 ms of solid black page sliding
    /// over the map, then a cut to white, filmed from a map text marker (the
    /// plain push of #2015, the lists' text rows #2243, Reduce Motion — and
    /// every text post since #3019).
    ///
    /// So a TEXT opening gets the text page's own ground (what
    /// `resolvedGround` settles on once the post lands, so the arrival is no
    /// change of tone), the text page's light theme for the screen and its
    /// bars (`arrivalHasMedia`), and the arrival's loading page on it. A media opening
    /// and an unknown one keep black: a light floor resolving to a black page
    /// is the same flash inverted, and nothing says which one is coming.
    ///
    /// Both calls decline on a feed that already has pages (the synchronous
    /// seed found the post): the loading page is not drawn, and the empty
    /// ground only feeds the resolver's no-pages branch.
    static func groundColdOpening(_ destination: UIViewController, opening: SnapFeedOpeningPage?) {
        guard opening == .text, let feed = destination as? SnapFeedViewController else { return }
        // First: the arrival's theme reads it, and a screen lent dark would
        // resolve the text ground to black.
        feed.opensOnText = true
        // The text page's own floor, at its level (#2901): in the dark the
        // elevated grey, never the media screen's black (#2723's flash).
        feed.setEmptyGround(feed.textPageFloor)
        // ⚠️ AFTER THE LANDING, never in the tap's turn (#2855): the loading
        // page is a whole panel.
        feed.presentLoadingPageAfterLanding()
    }
}

/// Keeps a plain push's swipe-to-dismiss alive for the length of the screen.
///
/// Same reason as above, different object: a navigation controller's delegate
/// is weak, a gesture recognizer does not retain its target, and the builder
/// that wires both is a value type. Without this the dismissal would be gone
/// before the first touch — which looks identical to never having attached one.
@MainActor
final class SlideDismissalRetainer {
    var dismissal: InteractiveSlideDismissal?
}
