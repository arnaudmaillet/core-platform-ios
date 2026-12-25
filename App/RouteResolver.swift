import ChatInterface
import CoreModels
import CoreNavigation
import Transitions
import DesignSystem
import FeedInterface
import MapsInterface
import OSLog
import ProfileInterface
import UIKit
import SearchInterface
import SettingsInterface

/// Maps `AppRoute`s onto the app shell. In-app taps, universal links, and push
/// notification payloads all end up here — one navigation code path.
///
/// Destinations are pushed onto the *currently selected* tab's stack (so back
/// returns to the origin); tab-owning routes select their tab first. The
/// navigator is held weakly and set by the shell when it starts, so routes
/// fired before login — or after logout — are logged and dropped, never crash.
@MainActor
final class RouteResolver: Router {
    weak var navigator: AppNavigating?
    /// ⚠️ A CLOSURE, like every other feature here, and NOT the value.
    ///
    /// `searchFeature` reaches the router, and the router IS this resolver, so
    /// handing the value in makes `routeResolver → searchFeature →
    /// routeResolver` a lazy cycle that recurses until the stack ends
    /// (`EXC_BAD_ACCESS` in `swift_beginAccess`, with the two getters
    /// alternating all the way down). The upload builder it replaced could be
    /// passed by value precisely because it needed no router.
    private let searchFeature: () -> any SearchFeatureBuilding
    /// Feature builders are resolved lazily: each one depends on this resolver
    /// (as its router), so injecting them directly would be a construction
    /// cycle. The closures are only called when a route actually fires.
    private let profileFeature: () -> any ProfileFeatureBuilding
    private let settingsFeature: () -> any SettingsFeatureBuilding
    private let feedFeature: () -> any FeedFeatureBuilding
    private let chatFeature: () -> any ChatFeatureBuilding
    /// The profile a handle (`GetProfileByHandle`) or a share token
    /// (`ResolveShareToken`) names — handed to the profile pushed for
    /// `.profileHandle` / `.profileShareToken`, which asks it once on screen.
    private let lookupProfile: ProfileLookingUp
    /// A place's page from a link (#985) — built by Maps, which owns the
    /// atlas and the flags; nil for a place it cannot name.
    private let makePlacePage: (PlaceLink, _ since: Date?) -> UIViewController?
    /// The Text Post screen with a showcase's card attached (#2216) —
    /// Upload's composer over Feed's screen, which Chat, the route's origin,
    /// can reach neither of. Nil: the route is dropped.
    private let makeShowcaseComposer: (PostEmbed) -> UIViewController?
    /// The "Edit post" sheet (#3109), Upload's: the profile and the feed,
    /// which offer it, can reach neither it nor each other.
    private let makePostEditor: (PostID) -> UIViewController?
    private let logger = Logger(subsystem: "cn.wynn.core-platform-ios", category: "navigation")
    /// The profile the router pushed last — what turns a second tap on the
    /// same author into nothing while that profile is the top screen, or
    /// while its push waits for a running transition (#778). Keyed by the
    /// handle or token for a profile still resolving one (#800).
    private var repeatProfiles = RepeatPushFilter<ProfileRouteKey>()

    init(
        searchFeature: @escaping () -> any SearchFeatureBuilding,
        profileFeature: @escaping () -> any ProfileFeatureBuilding,
        settingsFeature: @escaping () -> any SettingsFeatureBuilding,
        feedFeature: @escaping () -> any FeedFeatureBuilding,
        chatFeature: @escaping () -> any ChatFeatureBuilding,
        lookupProfile: @escaping ProfileLookingUp = { _ in .unavailable },
        makePlacePage: @escaping (PlaceLink, _ since: Date?) -> UIViewController? = { _, _ in nil },
        makeShowcaseComposer: @escaping (PostEmbed) -> UIViewController? = { _ in nil },
        makePostEditor: @escaping (PostID) -> UIViewController? = { _ in nil }
    ) {
        self.makePostEditor = makePostEditor
        self.makeShowcaseComposer = makeShowcaseComposer
        self.lookupProfile = lookupProfile
        self.makePlacePage = makePlacePage
        self.searchFeature = searchFeature
        self.profileFeature = profileFeature
        self.settingsFeature = settingsFeature
        self.feedFeature = feedFeature
        self.chatFeature = chatFeature
    }

    /// Pushes a destination, dropping any picker it is arriving *from*.
    ///
    /// Behaves as a plain push whenever no picker is on the stack, which is
    /// every route except the ones the compose flow emits.
    ///
    /// Every push goes through here rather than calling `pushViewController`
    /// directly, so the rule is a property of "the resolver pushed something"
    /// instead of a thing each new route has to remember. A screen that
    /// conforms to `TransientDestinationPicking` exists only to choose a
    /// destination; once one is on screen it would otherwise sit wedged
    /// underneath, and backing out of a thread you just opened would return you
    /// to a contact list rather than to Messages.
    ///
    /// When there IS one, it is replaced in a single `setViewControllers`
    /// rather than pushed-then-pruned: UIKit animates a stack whose last element
    /// is new exactly like a push, so this is the same transition with the
    /// picker simply absent from the result. Pruning afterwards would either
    /// fight the in-flight animation or have to be deferred into its completion,
    /// where an interactive pop can interleave.
    /// - `animated`: `false` skips the slide entirely. Only the search screen
    ///   asks for it, and for one reason: it opens the keyboard as soon as it
    ///   is on screen, and a push animation is time the keyboard spends
    ///   waiting. UIKit hands out no transition coordinator for an unanimated
    ///   push, so the destination's `viewDidAppear` claim runs immediately
    ///   instead of after a transition that no longer exists.
    private func push(
        _ destination: UIViewController,
        using navigator: AppNavigating,
        animated: Bool = true
    ) {
        guard let navigation = navigator.activeNavigationController else {
            // A sheet with no stack of its own (#3174): it leaves first, so
            // the destination lands where the viewer is.
            guard let sheet = navigator.frontmostScreen as? any RouteYieldingScreen else {
                repeatProfiles.stoppedWaiting(destination)
                return
            }
            sheet.yield { [weak self, weak navigator] in
                guard let self, let navigator else { return }
                push(destination, using: navigator, animated: animated)
            }
            return
        }
        // A route arriving while a transition runs (a deep link during a hero
        // flight) waits for it: UIKit would drop the push silently.
        guard navigation.transitionCoordinator == nil else {
            navigation.whenAtRest { [weak self] in
                self?.push(destination, using: navigator, animated: animated)
            }
            return
        }
        repeatProfiles.stoppedWaiting(destination)
        // A route at cold launch arrives before the window's first layout.
        navigation.layOutWindowIfUnsized()
        // The overwhelmingly common case takes the plain path, untouched. This
        // app drives pushes through custom navigation delegates — zoom
        // transitions, the pop-gesture enabler — and `setViewControllers` is a
        // different enough entry point that routing every ordinary push through
        // it would be a wide change to buy a narrow fix.
        guard navigation.viewControllers.contains(where: { $0 is TransientDestinationPicking }) else {
            navigation.pushViewController(destination, animated: animated)
            return
        }
        var stack = navigation.viewControllers
        // Filtered across the WHOLE stack, not just the top: a picker is only
        // ever reached from a destination already on it, so one cannot
        // legitimately be buried deeper. Sweeping is what keeps repeated
        // compose → thread → compose round trips from stacking pickers the
        // viewer can never see but must swipe back through.
        stack.removeAll { $0 is TransientDestinationPicking }
        stack.append(destination)
        navigation.setViewControllers(stack, animated: animated)
    }

    func route(to route: AppRoute) {
        guard let navigator else {
            logger.debug("No navigator; dropping route: \(String(describing: route))")
            return
        }
        // A second tap on the author whose profile was just pushed is the same
        // request, not a second push: during the slide the new profile is
        // already the top screen. A second tap on the same `@handle` too,
        // while the profile it pushed is still resolving it.
        // Either way round: the top profile answers to the id a handle
        // resolved to, and to the handle a profile opened by id loaded.
        if let key = route.profileRouteKey,
           repeatProfiles.isRepeat(
               key, topScreen: navigator.activeNavigationController?.topViewController,
               screenKeys: { ($0 as? ProfileRouteAnswering)?.profileRouteKeys ?? [] }
           ) {
            // Still the viewer's tap: a drawer it came from slides shut.
            navigator.closeOverlays()
            return
        }
        // A route that writes (opening a thread to message someone) needs an
        // account: a guest signs up first, and the route then runs as asked.
        // Checked here so every origin — a profile's button, a share sheet, a
        // deep link — is covered by one rule.
        if let action = route.gatedAction,
           let source = navigator.activeNavigationController ?? navigator.frontmostScreen,
           let gate = MemberGates.gate(from: source), !gate.isMember {
            Task { [weak self] in
                guard await gate.requireMember(for: action) else { return }
                self?.route(to: route)
            }
            return
        }
        // The notifications drawer slides shut as the destination arrives —
        // a tap on a notification is a route, and it lands underneath.
        navigator.closeOverlays()

        switch route {
        case .feed:
            // Not a tab switch: the feed is pushed onto the current tab's
            // stack (or popped back to, if already there) — openFeed owns
            // the dismiss-then-push choreography.
            navigator.openFeed()

        case .messages(let category):
            navigator.selectTab(.messages)
            navigator.activeNavigationController?.popToRootViewController(animated: true)
            // The inbox is the tab's root and already built: page it rather
            // than rebuild it, so an arriving route never resets the stack's
            // root under the user.
            (navigator.activeNavigationController?.viewControllers.first as? MessagesInboxCategorySelecting)?
                .setCategory(category, animated: false)

        case .personOnMap(let person):
            // The search's "View on map" (#2713): the map is the Home tab's
            // root, and it follows the person once it is the top screen again
            // — a flight started under a sliding screen would land unseen.
            onRoot(of: .home, using: navigator) { root in (root as? any MapPersonFocusing)?.focusOnMap(person) }

        case .postOnMap(let post, let point):
            onRoot(of: .home, using: navigator) { [weak self] root in
                guard let map = root as? any MapPostShowing else { return }
                map.showPost(post, at: point) { self?.openUnshown(post, over: root) }
            }

        case .ownPost(let post):
            onRoot(of: .profile, using: navigator) { [weak self] root in
                guard let profile = root as? any OwnPostShowing else { return }
                profile.showOwnPost(post) { self?.openUnshown(post, over: root) }
            }

        case .profile(let profileID, let stub):
            // Your own profile is a different screen, not a differently
            // labelled one: it carries Edit Profile, the settings gear and the
            // profile switcher. Deciding here — synchronously, from what the
            // origin already knew — is what makes the push land on the finished
            // personal profile instead of a stranger profile that discovers it
            // is you a round trip later and relabels itself.
            //
            // `makeCurrentUserProfileViewController` resolves the viewer from
            // the auth session, so `profileID` is not needed on this branch.
            //
            // `onLogout: nil` is the point, not an omission: a routed arrival
            // gets the personal profile *without* the settings gear and the
            // account switcher. Logging out or switching identity from inside a
            // deep stack would strand every screen beneath it on an identity
            // that no longer applies — those actions belong at the canonical
            // entry point only.
            let profile = makeProfile(profileID, stub: stub)
            // ⚠️ AT ONCE, ON ITS LOADING STATE (#778, the owner's rule
            // 2026-10-10: a push never waits on data). The header redacts in
            // place and the gallery shows its bones; the data cross-fades in
            // over the very frames it will occupy. It used to be held up to
            // 250 ms for its data (`PresentationHold`, charter P12a).
            pushProfile(profile, for: route, using: navigator)

        case .search:
            // ⚠️ NOT ANIMATED, and that is the whole point of this route being
            // different. The screen's job is a keyboard: it claims the field
            // the moment it appears, and with a push animation that claim waits
            // for the slide to finish before the keyboard even starts rising.
            // Skipping the slide takes the transition out of the sum — the
            // screen and its keyboard arrive together.
            //
            // ⚠️ AND IT IS A CROSS-DISSOLVE, NOT A CUT. A cut was tried
            // (`performWithoutAnimation` around the unanimated push, because
            // on iOS 26 `animated: false` alone still animated the wrapper's
            // frame — filmed as the list growing out of the top-left corner)
            // and read as brutal: the bar's items simply swapped. The dissolve
            // is the one native alternative to the slide that needs no
            // navigation delegate — see `crossDissolve`. The keyboard still
            // rises at once: the push inside is unanimated, so the screen's
            // `viewDidAppear` claims the field synchronously.
            let destination = searchFeature().makeSearchViewController()
            if let navigation = navigator.activeNavigationController {
                navigation.crossDissolve { [self] in
                    push(destination, using: navigator, animated: false)
                }
            } else {
                push(destination, using: navigator, animated: false)
            }

        case .profileHandle(let handle):
            // A tapped `@handle` or a `core-platform.click/@handle` link (#524). ⚠️ PUSHED
            // AT ONCE (#800): the profile resolves the handle behind its
            // skeleton, then loads like an author's. The lookup used to run
            // here first, with nothing on screen for the whole round trip. A
            // handle that names no one (renamed, deleted) says so inside the
            // pushed screen, and one that could not be asked offers Try Again.
            //
            // Your own handle lands on a routed profile, as it did when this
            // looked the id up and routed `.profile(id, stub: nil)`.
            routeToReference(.handle(handle), for: route, using: navigator)

        case .profileShareToken(let token):
            // A scanned QR code or a `core-platform.click/s/<token>` link (#412): pushed at
            // once and resolved by the screen, like a handle. A token the owner
            // reset, or links they switched off, read as no one.
            routeToReference(.shareToken(token), for: route, using: navigator)

        case .place(let link, let since):
            // A shared place (#985): the page alone, a plain push like a
            // hashtag's.
            guard let page = makePlacePage(link, since) else {
                logger.info("route .place: no page for \(String(describing: link), privacy: .public)")
                return
            }
            push(page, using: navigator)

        case .hashtag(let tag):
            // A tapped `#tag`, a hashtag completion, a searched `#tag` (#524):
            // a plain push, like a post's detail.
            push(searchFeature().makeHashtagViewController(tag: tag), using: navigator)

        case .post(let postID):
            // ONE POST SCREEN (#1577): the vertical feed on that post — a tapped
            // push notification, `-open-post`. A plain push the platform's own
            // edge pop dismisses, as `.postStream` explains.
            let feed = feedFeature().makePostFeedViewController(for: postID, opensComments: false)
            feed.hidesBottomBarWhenPushed = true
            push(feed, using: navigator)

        case .postStream(let postIDs):
            // The unified feed, not the single-post detail screen. Same
            // destination a Maps pin expands into — one repository and one post
            // cache behind it, so a tile the origin was showing is already warm.
            guard !postIDs.isEmpty else { return }
            // ⚠️ `ownsInteractiveDismissal: false` is load-bearing, not tidying.
            //
            // The snap feed defaults to claiming its own dismissal, because
            // every other way it is reached attaches a flight's grab or a slide
            // of its own. THIS push attaches neither — a route has no origin to
            // fly from and no screen-specific object to hang a gesture on — so
            // inheriting the claim meant `NativePopPolicy` refused the native
            // edge pop on behalf of a gesture that did not exist. The screen
            // rendered perfectly and answered no horizontal drag anywhere.
            //
            // Disclaiming hands the dismissal back to the platform, which is
            // exactly what a plain push should have. `hidesBottomBarWhenPushed`
            // is then the right way to manage the dock too: the objection to
            // that flag everywhere else in this app is that its choreography
            // does not scrub with a CUSTOM interactive pop, and there is no
            // custom pop here — this is UIKit's own, which the flag was written
            // for. `MainTabCoordinator.syncTabBarVisibility` already honours it.
            let feed = feedFeature().makeSnapFeedViewController(
                postIDs: postIDs, ownsInteractiveDismissal: false
            )
            feed.hidesBottomBarWhenPushed = true
            push(feed, using: navigator)

        case .comments(let postID):
            // The same screen, its comments up (#1577).
            let feed = feedFeature().makePostFeedViewController(for: postID, opensComments: true)
            feed.hidesBottomBarWhenPushed = true
            push(feed, using: navigator)

        case .conversation(let conversationID):
            let thread = chatFeature().makeConversationViewController(for: conversationID)
            push(thread, using: navigator)

        case .conversationMessage(let conversationID, let messageID):
            push(chatFeature().makeConversationViewController(for: conversationID, at: messageID), using: navigator)

        case .channel(let opening):
            // A showcase opens the channel itself (#3053): its thread, pushed
            // natively, as the map pushes a text post (#3019).
            push(chatFeature().makeChannelViewController(opening: opening), using: navigator)

        case .sendLink(let text, let profileID, let stub):
            // Same destination as `.messageUser`, with the composer seeded.
            let thread = chatFeature().makeDraftConversationViewController(
                with: profileID,
                displayName: stub?.displayName ?? "",
                prefill: text
            )
            push(thread, using: navigator)

        case .supervisionInvite(let code):
            // A family invite link or QR code (#417): the accept screen, the
            // code filled in. A guest signs up first (`gatedAction`).
            push(settingsFeature().makeSupervisionAcceptViewController(code: code), using: navigator)

        case .supervision(let otherAccountID):
            // A supervision notification (#1106): Family and Teens, then
            // that link's page if it still exists.
            push(settingsFeature().makeFamilyAndTeensViewController(openingSupervisionWith: otherAccountID), using: navigator)

        case .messageUser(let profileID, let stub):
            // Pushed immediately, with whatever identity the origin knew. The
            // thread finds-or-creates its conversation once it is on screen —
            // previously this awaited that call before pushing anything, which
            // is exactly as slow as it sounds from a tap.
            let thread = chatFeature().makeDraftConversationViewController(
                with: profileID,
                displayName: stub?.displayName ?? ""
            )
            push(thread, using: navigator)

        case .composeShowcase(let embed):
            // "Share as a Post" (#2216): PRESENTED, as the "+" menu's Text
            // Post is — making a post belongs to no stack — over whatever is
            // on top, once it is at rest (the creation sheet closing, the
            // channel's thread landing).
            guard let composer = makeShowcaseComposer(embed) else {
                logger.debug("No showcase composer; dropping the route")
                return
            }
            presentWhenAtRest(composer, using: navigator)

        case .editPost(let postID):
            // Over whatever is on top, once the menu or the share sheet it
            // was asked from has closed.
            guard let editor = makePostEditor(postID) else {
                logger.debug("No post editor; dropping the route")
                return
            }
            presentWhenAtRest(editor, using: navigator)

        case .ownPostStanding(let postID, let standing):
            push(settingsFeature().makePostDecisionViewController(for: postID, standing: standing), using: navigator)
        }
    }
}

extension RouteResolver {
    /// The profile a handle or a token names, pushed before anyone knows whose
    /// it is (#800).
    private func routeToReference(
        _ reference: ProfileReference, for route: AppRoute, using navigator: AppNavigating
    ) {
        let profile = profileFeature().makeProfileViewController(resolving: reference, lookup: lookupProfile)
        pushProfile(profile, for: route, using: navigator)
    }

    /// The profile a `.profile` route pushes — the viewer's own when the
    /// stub says so. No balance on its bar (#2475, revising #2336).
    private func makeProfile(_ profileID: ProfileID, stub: ProfileIdentityStub?) -> UIViewController {
        let profile: UIViewController = if stub?.isSelf == true {
            profileFeature().makeCurrentUserProfileViewController(onLogout: nil, identityStub: stub)
        } else {
            profileFeature().makeProfileViewController(for: profileID, identityStub: stub)
        }
        return profile
    }

    /// Presents `screen` over the top of the active presentation chain, once
    /// nothing is moving: a presentation asked for during a push or a
    /// dismissal is dropped by UIKit, and the showcase's route follows the
    /// creation sheet's close and the thread's push (#2216).
    private func presentWhenAtRest(_ screen: UIViewController, using navigator: AppNavigating, attempts: Int = 0) {
        let navigation = navigator.activeNavigationController
        // A push or a pop on the stack: once it lands.
        if let navigation, navigation.transitionCoordinator != nil {
            navigation.whenAtRest { [weak self, weak navigator] in
                guard let self, let navigator else { return }
                presentWhenAtRest(screen, using: navigator, attempts: attempts)
            }
            return
        }
        // A sheet with no stack presents too: it is still there afterwards.
        guard var presenter = navigation ?? navigator.frontmostScreen else { return }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        // A sheet still closing above: asked again shortly, a bounded number
        // of times — a presentation that never settles drops the route.
        guard presenter.presentedViewController == nil else {
            guard attempts < 20 else {
                logger.info("a presented route's screen never found a settled presentation")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak navigator] in
                guard let self, let navigator else { return }
                presentWhenAtRest(screen, using: navigator, attempts: attempts + 1)
            }
            return
        }
        presenter.present(screen, animated: true)
    }

    /// The screen a route would push, for a caller that pushes it itself —
    /// a swipe's interactive push (#1525). A profile only, for now: what a
    /// leftward swipe hangs on the feed and the conversation. Profile routes
    /// are not gated, so a guest gets one too.
    func destination(for route: AppRoute) -> UIViewController? {
        switch route {
        case .profile(let profileID, let stub):
            return makeProfile(profileID, stub: stub)
        default:
            return nil
        }
    }

    /// `tab`, back at its root, which `then` is handed once it is the top
    /// screen again and nothing moves.
    private func onRoot(
        of tab: AppTab, using navigator: AppNavigating, then: @escaping @MainActor (UIViewController) -> Void
    ) {
        navigator.selectTab(tab)
        guard let navigation = navigator.activeNavigationController else { return }
        navigation.popToRootViewController(animated: true)
        navigation.whenAtRest { [weak navigation] in
            if let root = navigation?.viewControllers.first { then(root) }
        }
    }

    /// `post` never showed on `root`: opened all the same, without a flight
    /// from it — unless the viewer has gone elsewhere meanwhile.
    private func openUnshown(_ post: PostID, over root: UIViewController) {
        guard let navigation = navigator?.activeNavigationController, navigation.topViewController === root,
              navigation.presentedViewController == nil else { return }
        route(to: .postStream([post]))
    }

    /// Records a profile push for the repeat filter, under the route's own
    /// key (its id, or the handle / token it still resolves), then pushes it.
    private func pushProfile(_ profile: UIViewController, for route: AppRoute, using navigator: AppNavigating) {
        if let key = route.profileRouteKey {
            repeatProfiles.willPush(
                key, screen: profile,
                isTransitioning: navigator.activeNavigationController?.transitionCoordinator != nil
            )
        }
        push(profile, using: navigator)
    }
}

private extension AppRoute {
    /// The account a route needs before it runs, or nil for one anybody may
    /// follow (reading a post, a profile, a place).
    var gatedAction: GatedAction? {
        switch self {
        case .messageUser(_, let stub), .sendLink(_, _, let stub):
            .message(handle: stub?.handle)
        // The inbox is a member's: its tab is greyed out for a guest, so a
        // route there (a deep link, a notification) asks them to sign up and
        // lands once they have.
        case .messages, .conversation, .conversationMessage, .channel:
            .inbox
        // Linking a family account needs one.
        case .supervisionInvite, .supervision:
            .supervision
        // Posting needs an account, as the "+" menu's does.
        case .composeShowcase, .editPost:
            .create
        default:
            nil
        }
    }
}
