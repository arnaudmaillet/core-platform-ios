import AppPreferences
import AuthInterface
import CoreModels
import FeedInterface
import CoreNavigation
import Transitions
import Instrumentation
import LaunchArguments
import CoreRealtime
import CoreStorage
import DesignSystem
import MediaPlayback
import PostSurfaces
import PostGrid
import MediaCore
import MapsInterface
import SettingsInterface
import UIKit
import VoiceKit
import VoiceKitUI
#if DEBUG
import CoreNetworkingMocks
import MediaPlaybackFixtures
#endif
#if DEBUG
import ChatInterface
import DebugTools
#endif

/// Root coordinator. Owns the window and the top-level state machine:
/// launching → shell. It is the single observer of
/// `AuthSessionProviding.stateUpdates()`; nothing else in the app touches the
/// window.
///
/// ⚠️ **THE SHELL NO LONGER WAITS FOR AN ACCOUNT** (guest mode, #438). The
/// first auth state builds it whatever that state is, and later states only
/// tell it who the viewer is now: a sign-out returns to guest browsing in the
/// same shell, and a sign-in — made from the sheet a guest opened — keeps
/// whatever screen they were on. The login screen is never the window's root.
final class AppCoordinator: Coordinator, SignUpPresenting {

    var childCoordinators: [Coordinator] = []

    private let window: UIWindow
    private let container: AppContainer
    private var stateObservation: Task<Void, Never>?
    private var mainTabCoordinator: MainTabCoordinator?
    private var stakeRefunds: AnyObject?
    /// A link that arrived before the shell existed (a cold launch from a
    /// link), opened once it does.
    private var pendingDeepLink: AppRoute?

    /// The sign-in flow a guest opened, presented over the shell; dismissed
    /// when the session lands.
    private weak var presentedSignIn: UIViewController?
    /// Who is waiting on the sheet that is up: the member gate (true once a
    /// session lands, false if the sheet is closed or swiped away).
    private var signUpCompletions: [@MainActor (Bool) -> Void] = []
    #if DEBUG
    /// Latches the launch-argument deep links to one application per process.
    private var hasAppliedLaunchArguments = false
    #endif

    init(window: UIWindow, container: AppContainer) {
        self.window = window
        self.container = container
    }

    /// Opens a link into the app — a universal link on `core-platform.click` or the
    /// `wynn:` scheme (#524). False for one the app does not know. A link
    /// that arrives before the shell exists waits for it.
    @discardableResult
    func open(_ url: URL) -> Bool {
        guard let route = AppRoute(deepLink: url) else { return false }
        if mainTabCoordinator == nil {
            pendingDeepLink = route
        } else {
            container.router.route(to: route)
        }
        return true
    }

    func start() {
        #if DEBUG
        // `-first-layout-trace`: names the animation block that captures a
        // screen's first layout (the "unfolds from the top-left" defect).
        // Installed before the first root so the launch swap is covered too.
        FirstLayoutTrace.installIfRequested()
        // `-presentation-budget`: times the run-loop turn that brings each
        // screen on and names the frames it spent it in (charter P2).
        PresentationBudget.installIfRequested()
        // `-interaction-latency`: every input's time to its first frame on
        // screen, against the 100 ms rule (#2116, charter P16).
        InteractionLatency.installIfRequested()
        // `-hero-split`: the finger's lift to the hero's first moving frame,
        // step by step (#3206).
        HeroOpeningSplit.installIfRequested()
        #endif
        container.memberGate.presenter = self
        // The link detector's first match, off the main thread, before the
        // first profile renders a bio (#2116).
        TextEntityScanner.prewarmLinks()
        // And what the device unlocks with, for App Lock's settings (#2116).
        DeviceAuthenticator.prewarm()
        #if DEBUG
        // `-latency-bench`: UIKit's own floor per kind of response (#2116).
        if LatencyBench.isRequested {
            window.rootViewController = LatencyBench.makeRoot()
            window.makeKeyAndVisible()
            return
        }
        // `-lens-lab`: the selector lens bench, alone in the window (#1748).
        if LensLab.isRequested {
            window.rootViewController = LensLab.makeRoot()
            window.makeKeyAndVisible()
            return
        }
        // `-top-fade-lab`: where the soft top fade really ends (#2286).
        if TopFadeLab.isRequested {
            window.rootViewController = TopFadeLab.makeRoot()
            window.makeKeyAndVisible()
            return
        }
        // `-voice-lab`: the voice messages' engine on a bench (#2101).
        if VoiceLab.isRequested {
            window.rootViewController = VoiceLab.makeRoot()
            window.makeKeyAndVisible()
            return
        }
        // `-voice-catalog`: the voice component's three sizes (#2205), also
        // in the dashboard's Screens.
        if VoiceCatalogViewController.isRequested {
            window.rootViewController = UINavigationController(rootViewController: VoiceCatalogViewController())
            window.makeKeyAndVisible()
            return
        }
        // `-embed-catalog`: the embed card's sizes and states (#2216), also
        // in the dashboard's Screens.
        if EmbedCatalogViewController.isRequested {
            window.rootViewController = UINavigationController(
                rootViewController: EmbedCatalogViewController(pipeline: container.imagePipeline)
            )
            window.makeKeyAndVisible()
            return
        }
        #endif
        let launch = LaunchViewController()
        ScreenGroundRule.current.dress(launch) // a window's root stands on its ground (#2901)
        window.rootViewController = launch
        window.makeKeyAndVisible()
        // What a channel showcase's card does (#2216), made on its first tap:
        // a trait every card under the window reads when tapped (#2506).
        window.traitOverrides.channelEmbedActions = container.channelEmbedActions
        // "Save to Photos" (#3111), read by a post's menus the same way.
        window.traitOverrides.postMediaSaves = container.makePostMediaSaves()
        // The blur behind the status bar, on every screen and through every
        // transition: one band in the window, over everything the app draws —
        // see `StatusBarBlurView`. Root swaps replace the root's view only.
        StatusBarBlurView.install(in: window)
        // A stake the server did not spend is told, on whatever is in front (#1775).
        stakeRefunds = container.makeStakeRefundNotices(in: window)
        #if DEBUG
        FirstLayoutTrace.selfTestIfRequested(in: window)
        // `-animation-audit`: every running animation, every 5 s (#580).
        AnimationAudit.startIfRequested()
        // `-bar-touch-audit`: taps in the bars' areas that reach content (#562).
        BarTouchAudit.startIfRequested(in: window)
        // `-status-bar-blur-audit`: the band, every frame, and every blur
        // under it per screen.
        StatusBarBlurAudit.installIfRequested(in: window)
        #endif

        #if DEBUG
        // Dev convenience: `-mock-auto-login` signs into the mock BFF fixture
        // account, skipping the login form on every run/screenshot cycle. It
        // owns the whole startup sequence, because WHEN the observation starts
        // decides how many shells get built — see `startWithMockAutoLogin`.
        if LaunchArgument.mockAutoLogin.isPassed() {
            startWithMockAutoLogin()
            return
        }
        // `-guest`: signs out first, so the run starts as a fresh install's
        // first launch would — browsing with no account. With
        // `-guest-sign-in-after <seconds>`, the guest then signs in to the mock
        // fixture account by itself: the guest → member transition, with no
        // typing (the simulator drops keystrokes while the keyboard rises).
        if LaunchArgument.guest.isPassed() {
            let container = self.container
            let sessionManager = container.authSession
            let arguments = ProcessInfo.processInfo.arguments
            let signInAfter = LaunchArgument.guestSignInAfter.doubleValue(in: arguments)
            // `-guest-sign-out-after <seconds>`: and then out again, that many
            // seconds after the sign-in — the member → guest leg of the bar
            // (#626), with no Settings walk to the log-out row.
            let signOutAfter = LaunchArgument.guestSignOutAfter.doubleValue(in: arguments)
            Task { [weak self] in
                await sessionManager.logout()
                self?.observeAuthState()
                guard let signInAfter else { return }
                try? await Task.sleep(for: .seconds(signInAfter))
                await container.signInWithCode(email: MockAuthService.demoEmail, code: MockAuthService.verificationCode)
                guard let signOutAfter else { return }
                try? await Task.sleep(for: .seconds(signOutAfter))
                await sessionManager.logout()
            }
            return
        }
        #endif

        observeAuthState()
    }

    /// Subscribes to the auth-state stream and renders every state it carries.
    ///
    /// `stateUpdates()` yields the CURRENT state on subscribe and then each
    /// change, so the moment this is called is itself a decision about what gets
    /// rendered — not merely when.
    private func observeAuthState() {
        // Here, not in `start()`: under `-mock-auto-login` this runs after the
        // logout-then-login, which must not read as a change of viewer.
        container.observeViewerTransitions()
        stateObservation = Task { [weak self] in
            guard let container = self?.container else { return }
            let realtimeClient = container.realtimeClient
            for await state in await container.authSession.stateUpdates() {
                LaunchTimeline.mark("auth.firstState")
                self?.render(state)
                // Realtime lifecycle is driven here, in auth-state order, rather
                // than via detached Tasks in render() — otherwise a rapid
                // logout→login (e.g. auto-login) races start/stop and can leave
                // the client stopped.
                switch state {
                case .authenticated: await realtimeClient.start()
                case .unauthenticated: await realtimeClient.stop()
                }
            }
        }
    }

    #if DEBUG
    /// Signs into the mock BFF fixture account, then starts observing.
    ///
    /// **The order is the point.** Logout has to come first — a keychain session
    /// persisted from a previous run is always stale against the fresh
    /// in-process mock BFF — and observing before it produced
    /// `.authenticated` → `.unauthenticated` → `.authenticated`: the app built
    /// an ENTIRE tab shell for the stale session, tore it down, and built a
    /// second one. Two authenticated renders meant the launch-argument deep
    /// links below fired twice and pushed two identical screens, which made
    /// every transition recording unreadable (a pop revealed the duplicate
    /// underneath and read as the pop reverting).
    ///
    /// Subscribing after the login resolves collapses that to a single render:
    /// `stateUpdates()` replays the current state on subscribe, so nothing is
    /// missed by arriving late, and the launch screen stays up for the round
    /// trip instead of flashing the login form on the way past.
    private func startWithMockAutoLogin() {
        let container = self.container
        let sessionManager = container.authSession
        let autoLogin = container.environment.autoLoginCode
        let composeDemo = LaunchArgument.mockComposeDemo.isPassed()
        let composeVideoDemo = LaunchArgument.mockComposeVideoDemo.isPassed()
        let composer = container.composeDemo
        Task { [weak self] in
            await sessionManager.logout()
            if let autoLogin {
                await container.signInWithCode(email: autoLogin.email, code: autoLogin.code)
            }
            self?.observeAuthState()
            // Exercises the real upload+create+publish flow so the compose
            // wiring is verifiable without driving the picker UI.
            if composeDemo {
                try? await Task.sleep(for: .seconds(2))
                await composer.publish(image: Self.demoImage(), caption: "Shipped M4: photo upload + compose 🚀")
            }
            // Same, for the video path: one of the corpus's clips, with its
            // sound (a synthesized one without the bundle), through export →
            // upload → publish, then played from what was uploaded (#3132).
            if composeVideoDemo {
                try? await Task.sleep(for: .seconds(2))
                let clips = PlaceholderVideoFetcher(bundledClip: { MockClipCatalog.shared.fileURL(forVideo: $0) })
                if let source = try? await clips.playableURL(for: URL(string: "mock://video/clip-209?w=720&h=1280")!) {
                    await composer.publish(videoAt: source, caption: "My first video post 🎬")
                }
            }
        }
    }
    #endif

    deinit {
        stateObservation?.cancel()
    }

    #if DEBUG
    /// A recognizable gradient stand-in for a picked photo (portrait 3:4).
    private static func demoImage() -> UIImage {
        let size = CGSize(width: 1080, height: 1440)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let colors = [UIColor.systemIndigo.cgColor, UIColor.systemTeal.cgColor] as CFArray
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 1]
            )!
            ctx.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: size.width, y: size.height),
                options: []
            )
        }
    }
    #endif

    private func render(_ state: AuthState) {
        let isMember: Bool
        switch state {
        case .unauthenticated: isMember = false
        case .authenticated: isMember = true
        }
        container.memberGate.isMember = isMember
        // Whose saves, drafts and wallet the stores hold — first, so the gift
        // below lands in the arriving account's wallet.
        container.enterStorageScope(for: state)
        // The welcome gift: a guest's opens (once per device), a member's
        // first arrival credits whatever it holds and closes it for good.
        // Neither while the economy is paused (#3096): nothing is credited, and
        // the gift is as it was when the economy comes back.
        if Economy.isOn {
            if isMember {
                container.welcomeGift.settle(into: container.walletStore)
            } else {
                container.welcomeGift.open()
            }
        }
        guard let tabCoordinator = mainTabCoordinator else {
            showShell(isMember: isMember)
            if isMember {
                didSignIn()
            } else if Self.launchedAsGuest, let tabCoordinator = mainTabCoordinator {
                // A `-guest` run takes its deep links as the guest it is — the
                // way a guest smoke test reaches a profile or a post. Once
                // only: a sign-in later in the run does not replay them.
                applyLaunchArguments(to: tabCoordinator)
            }
            return
        }
        tabCoordinator.viewerDidChange(isMember: isMember)
        if isMember { didSignIn() }
    }

    /// Builds the shell once, for whoever the first auth state says is here.
    private func showShell(isMember: Bool) {
        let sessionManager = container.authSession
        let tabCoordinator = MainTabCoordinator(
            container: container,
            isMember: isMember,
            onLogout: { [container] in
                Task {
                    // While the session can still say who it is: this install
                    // stops receiving the departing profile's pushes (#651).
                    await container.pushNotifications.signOut()
                    await sessionManager.logout()
                }
            },
            onSignIn: { [weak self] in self?.presentSignUp(for: nil) { _ in } }
        )
        tabCoordinator.start()
        // Routes resolve against this shell for the rest of the process.
        container.routeResolver.navigator = tabCoordinator
        mainTabCoordinator = tabCoordinator
        setRoot(tabCoordinator.rootViewController)
        if let pendingDeepLink {
            self.pendingDeepLink = nil
            container.router.route(to: pendingDeepLink)
        }
        // A tap on a notification that launched the app, now that it can land.
        container.pushNotifications.routePending()
        #if DEBUG
        // `-gate-demo`: asks the member gate for a like ~2 s in, as a gated tap
        // would, and logs the answer — so the sheet's prompt and its close /
        // sign-in outcomes are verifiable before any control is gated (#440).
        if LaunchArgument.gateDemo.isPassed() {
            let gate = container.memberGate
            Task {
                try? await Task.sleep(for: .seconds(2))
                let passed = await gate.requireMember(for: .like)
                print("[qa] gate-demo: requireMember(.like) -> \(passed)")
            }
        }
        // `-button-catalog`: every button the app wears, as its screen
        // configures it, with its states — see `AppButtonCatalogViewController`.
        if LaunchArgument.buttonCatalog.isPassed() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let shell = self?.mainTabCoordinator?.rootViewController else { return }
                let catalog = UINavigationController(rootViewController: AppButtonCatalogViewController())
                catalog.modalPresentationStyle = .fullScreen
                shell.present(catalog, animated: false)
            }
        }
        // `-haptic-playground` (`-haptic-catalog`, its old name, still works):
        // every haptic, to feel and choose on a device (#1882, #2193) — see
        // `HapticPlaygroundViewController`. Also in the debug dashboard's Labs.
        let arguments = ProcessInfo.processInfo.arguments
        if LaunchArgument.hapticPlayground.isPassed(in: arguments) || LaunchArgument.hapticCatalog.isPassed(in: arguments) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let shell = self?.mainTabCoordinator?.rootViewController else { return }
                let catalog = UINavigationController(rootViewController: HapticPlaygroundViewController())
                catalog.modalPresentationStyle = .fullScreen
                shell.present(catalog, animated: false)
            }
        }
        // `-button-gallery`: every AppButton aspect, size and state, and its
        // motions on demand (#931), over the app.
        if LaunchArgument.buttonGallery.isPassed() {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let shell = self?.mainTabCoordinator?.rootViewController else { return }
                let gallery = UINavigationController(rootViewController: AppButtonGalleryViewController())
                gallery.modalPresentationStyle = .fullScreen
                shell.present(gallery, animated: false)
            }
        }
        #endif
    }

    /// The sign-in flow, over whatever the guest is looking at, titled with
    /// the reason a gated action opened it. It is not the window's root any
    /// more, so it carries a close button; `completion` hears true when a
    /// session lands, false when the sheet is closed or swiped away.
    func presentSignUp(for action: GatedAction?, completion: @escaping @MainActor (Bool) -> Void) {
        signUpCompletions.append(completion)
        guard presentedSignIn == nil else { return }
        guard let shell = mainTabCoordinator?.rootViewController else {
            finishSignUp(signedIn: false)
            return
        }
        let flow = container.authFeature.makeSignInViewController(prompt: signUpPrompt(for: action))
        // ⚠️ EVERY way the sheet leaves must answer the gate, or the action
        // that opened it waits forever and the gate never opens a sheet again:
        // a swipe, a confirmed Stop once a code was sent (#1811 — there is no
        // close button), VoiceOver's escape, and a dismissal from elsewhere (a
        // route selecting a tab dismisses whatever is presented). Only the
        // sheet's own disappearance sees them all. A sign-in answers true
        // first, so the false here is then a no-op.
        let signIn = SignInSheetContainer(content: flow) { [weak self] in
            self?.finishSignUp(signedIn: false)
        }
        // A sheet over what the guest was doing, not a screen instead of it:
        // the method list exactly as tall as its content (#563), the form at
        // full height (#1811). The flow owns the detents and the swipe's
        // confirmation (`ContentFittingNavigationController.fit`).
        if let sheet = signIn.adoptSheet() {
            if let fitting = flow as? any SheetContentFitting {
                fitting.fit(sheet, fallback: Self.signUpFallbackHeight)
            } else {
                sheet.detents = [.large()]
            }
            sheet.prefersGrabberVisible = true
        }
        presentedSignIn = signIn
        StakeShop.topPresenter(over: shell).present(signIn, animated: true)
    }

    /// The sheet's height while a step has none to give yet (it has not been
    /// laid out, or it is not a table) — the methods screen's old resting
    /// height.
    private static let signUpFallbackHeight: CGFloat = 540

    /// The sheet's headline: the action's own words. A guest is never told about the welcome gift
    /// nor an amount of likes waiting (#1146, the owner 2026-10-14): the
    /// server still credits it at sign-up, silently.
    private func signUpPrompt(for action: GatedAction?) -> String? {
        action?.signUpPrompt
    }

    /// A login that resumed a self-deactivated account (#385, backend #650)
    /// says so once: the profiles are visible again.
    private func welcomeBackIfReactivated() {
        Task { @MainActor [weak self] in
            guard let self, await container.authSession.consumeReactivationNotice() else {
                // A login that didn't reactivate anything: a deletion recorded
                // here is no longer pending (or was cancelled elsewhere).
                PendingDeletionNotice.clear()
                return
            }
            let message = PendingDeletionNotice.consume()
                ? "Welcome back, your account deletion was cancelled"
                : "Welcome back, your account is active again"
            // After the shell has swapped in and the sign-in sheet (if any)
            // has gone, over the screen on top of the active tab (or over a
            // sheet covering it — `Feedback` finds it, #804).
            try? await Task.sleep(for: .milliseconds(600))
            guard let screen = mainTabCoordinator?.activeNavigationController?.topViewController else { return }
            Feedback.success(message, from: screen)
        }
    }

    /// After the sign-in flow has gone, over the shell: a passkey offer
    /// (#840 — after a sign-up, or a code / Apple sign-in while the account
    /// has none, at most monthly), THEN the notifications question a sign-up
    /// asks once (#666) — one after the other, never two prompts at once.
    /// A sign-in never asks about notifications.
    private func offerPasskeyThenAskForNotifications() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let sessionManager = container.authSession
            let afterSignUp = await sessionManager.consumeSignUpNotice()
            let offer = await sessionManager.consumePasskeyOffer()
            try? await Task.sleep(for: .milliseconds(600))
            if offer != nil {
                await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                    container.settingsFeature.presentPasskeyOfferIfDue(
                        on: { [weak self] in self?.mainTabCoordinator?.activeNavigationController?.topViewController },
                        afterSignUp: offer == .signUp,
                        completion: { done.resume() }
                    )
                }
            }
            if afterSignUp { container.pushNotifications.askAfterSignUp() }
        }
    }

    private func finishSignUp(signedIn: Bool) {
        let completions = signUpCompletions
        signUpCompletions = []
        for completion in completions {
            completion(signedIn)
        }
    }

    /// A session landed: put away the sign-in flow if a guest opened one, and
    /// start what only a member has.
    private func didSignIn() {
        // This install's push token, for the profile just signed in (#651).
        container.pushNotifications.registerIfAllowed()
        if let sheet = presentedSignIn {
            // Signed in from the sheet: say so once it is gone, over the
            // screen the guest was on — where the action they started has
            // just landed.
            // From what presented it: the sheet may itself be presenting the
            // form's own sheet (#1908), and `dismiss` on a presenter closes
            // only what it presented: `closePresentation` asks the sheet's own
            // presenter, which closes the form's sheet with it.
            sheet.closePresentation { [weak self] in
                // The screen on top of the active tab: its safe area clears the
                // tab bar, which the shell's own view does not.
                guard let screen = self?.mainTabCoordinator?.activeNavigationController?.topViewController
                else { return }
                Feedback.success("You're signed in", from: screen)
            }
        }
        finishSignUp(signedIn: true)
        welcomeBackIfReactivated()
        offerPasskeyThenAskForNotifications()
        #if DEBUG
        // `-mock-likes-still`: no ticking like counts — so a refresh can
        // come back with exactly what it had (`-profile-stretch-sweep`'s
        // identical landing).
        if container.environment == .mock,
           !LaunchArgument.mockLikesStill.isPassed() {
            container.startMockRealtimeDemo()
        }
        #endif
        guard let tabCoordinator = mainTabCoordinator else { return }
        applyLaunchArguments(to: tabCoordinator)
    }

    /// `-guest`: the run starts signed out (see `start()`).
    private static var launchedAsGuest: Bool {
        #if DEBUG
        LaunchArgument.guest.isPassed()
        #else
        false
        #endif
    }

    private func applyLaunchArguments(to tabCoordinator: MainTabCoordinator) {
        #if DEBUG
        // Launch arguments describe how this PROCESS was started, so they
        // are applied once and never replayed — a mid-session logout→login
        // signs in again, and re-firing the original deep links would push
        // screens the user never asked for.
        guard !hasAppliedLaunchArguments else { return }
        hasAppliedLaunchArguments = true

        // Dev convenience: `-open-profile <id>` fires a profile route once
        // the shell is up — the same code path universal links and taps use
        // — so cross-tab routing is testable without driving the UI.
        let arguments = ProcessInfo.processInfo.arguments
        if let id = LaunchArgument.openProfile.value(in: arguments) {
            container.router.route(to: .profile(ProfileID(id), stub: nil))
        }
        // `-open-profile-delayed <id> [seconds]` fires the same route
        // after a delay (default ~3s), so a profile ABOVE a pushed feed's
        // custom nav delegate is reachable without driving a cell tap (the
        // swipe-back-over-feed regression surface). The optional seconds
        // lets the route land after slower setups — e.g.
        // `-snap-comments-demo`'s engagement, for the engaged-outbound-push
        // handoff surface.
        //
        // ⚠️ `-select-tab N` PUSHES NO FEED. It indexes `AppTab.allCases`
        // (0 Home, 1 Messages, 2 Profile since #2453; Home was Explore until
        // #2617) and selects a root.
        // The default 3 s is only a delay; a feed to land above has to be
        // opened by something else (e.g. a `-snap-*` / `-maps-open-*` hook),
        // timed with the seconds knob.
        if let rawID = LaunchArgument.openProfileDelayed.value(in: arguments) {
            let id = ProfileID(rawID)
            let delay = LaunchArgument.openProfileDelayed.value(at: 2, in: arguments).flatMap { Double($0) } ?? 3.0
            let router = container.router
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                router.route(to: .profile(id, stub: nil))
            }
        }
        // `-open-profile-stubbed <id> <handle> <name>` fires the same route
        // WITH an identity stub — the feed-origin path — so the pre-seeded
        // navigation chrome is verifiable without driving a cell tap.
        if let rawID = LaunchArgument.openProfileStubbed.value(in: arguments),
           let handle = LaunchArgument.openProfileStubbed.value(at: 2, in: arguments),
           let displayName = LaunchArgument.openProfileStubbed.value(at: 3, in: arguments) {
            container.router.route(to: .profile(
                ProfileID(rawID),
                stub: ProfileIdentityStub(handle: handle, displayName: displayName)
            ))
        }
        if let id = LaunchArgument.openPost.value(in: arguments) {
            container.router.route(to: .post(PostID(id)))
        }
        #if DEBUG
        // `-open-voice-post [n]` (#2207): the mock's n-th seeded voice post
        // (one text post in five speaks), for checking a voice post's page
        // without hunting for one. With `-voice-posts` it is drawn speaking.
        if LaunchArgument.openVoicePost.isPassed(in: arguments) {
            let turn = LaunchArgument.openVoicePost.intValue(in: arguments) ?? 0
            let dataset = container.mockBackend.dataset
            let ids = dataset.posts.lazy.filter { dataset.seededVoice(forPostID: $0.postID) != nil }.map(\.postID)
            if !ids.isEmpty {
                let all = Array(ids)
                container.router.route(to: .post(PostID(all[turn % all.count])))
            }
        }
        // `-open-showcase [n]` (#2216): the mock's n-th channel showcase, in
        // the corpus's order — the channels come in turn (Join, Request to
        // join, Requested, Open, the viewer's own, deleted, private), so 0–6
        // open one of each. With `-channels` it is drawn with its card.
        if LaunchArgument.openShowcase.isPassed(in: arguments) {
            let turn = LaunchArgument.openShowcase.intValue(in: arguments) ?? 0
            let dataset = container.mockBackend.dataset
            let showcases = dataset.channelShowcases()
            let ids = dataset.posts.map(\.postID).filter { showcases[$0] != nil }
            if !ids.isEmpty {
                container.router.route(to: .post(PostID(ids[turn % ids.count])))
            }
        }
        // `-open-showcase-channel [n]` (#3053): the same showcase's CHANNEL,
        // as its map pin opens it — the thread drawn from the card, its
        // placeholder messages' content blurred while the viewer may not
        // read it. The same turns: 1 on request
        // never asked, 2 requested, 0 public, 3 subscribed, 5 deleted.
        if LaunchArgument.openShowcaseChannel.isPassed(in: arguments) {
            let turn = LaunchArgument.openShowcaseChannel.intValue(in: arguments) ?? 0
            let backend = container.mockBackend
            let showcases = backend.dataset.channelShowcases()
            let posts = backend.dataset.posts.filter { showcases[$0.postID] != nil }
            if let post = posts.isEmpty ? nil : posts[turn % posts.count], let pick = showcases[post.postID],
               let channel = backend.chatService.channelEmbed(pick.conversationID) {
                let author = backend.dataset.authors.first { $0.profileID == post.authorProfileID }
                let pitch = ChannelPitch.of(
                    authorName: author?.displayName, avatarURL: author.flatMap { URL(string: $0.avatarURL) }, text: pick.text
                )
                container.router.route(to: .channel(ChannelOpening(channel: channel, pitch: pitch)))
            }
        }
        #endif
        // `-open-unavailable-profile [hidden|suspended]` (#447): one of the
        // mock's seeded profiles no one but their owner reads
        // (`MockSocialServices.hiddenProfiles`), which reads "This account
        // isn't available". Pair `-open-post <id>` with `-mock-takedown <id>`
        // for a post moderation removed.
        if LaunchArgument.openUnavailableProfile.isPassed(in: arguments) {
            let kind = LaunchArgument.openUnavailableProfile.value(in: arguments) ?? "suspended"
            container.router.route(to: .profile(ProfileID(kind == "hidden" ? "prof-hidden" : "prof-suspended"), stub: nil))
        }
        // `-open-place <CC>` (#1599): a country's place page, as its share
        // link opens it (#985) — the one way to reach a place page on a
        // simulator, whose mock markers are single posts.
        if let code = LaunchArgument.openPlace.value(in: arguments) {
            container.router.route(to: .place(.country(code: code.uppercased())))
        }
        // `-open-hashtag <tag>`: a tag's posts (#524), as a tapped `#tag` opens them.
        if let tag = LaunchArgument.openHashtag.value(in: arguments) {
            container.router.route(to: .hashtag(tag))
        }
        if let id = LaunchArgument.openComments.value(in: arguments) {
            container.router.route(to: .comments(PostID(id)))
        }
        // `-open-messages [all|requests|suggestions]` selects the Messages
        // root tab on launch and pages the inbox to a category — swipes
        // can't be injected in-sim, so this is how the Requests and
        // Suggestions surfaces are reachable for verification.
        if LaunchArgument.openMessages.isPassed(in: arguments) {
            let category = LaunchArgument.openMessages.value(in: arguments).flatMap { MessagesCategory(rawValue: $0) } ?? .all
            container.router.route(to: .messages(category))
        }
        if let id = LaunchArgument.openConversation.value(in: arguments) {
            container.router.route(to: .conversation(ConversationID(id)))
        }
        // `-open-conversation-settled <id>` fires the same route ~2s in —
        // after the Messages list has loaded — reproducing the tap-a-row
        // path (warm identity directory, header present during the push),
        // where the immediate variant above is a cold deep link.
        //
        // ⚠️ "LOADED" IS NOW CHECKED, NOT ASSUMED. At a fixed 2 s a slow
        // boot or `-mock-latency` pushed the thread over a skeleton — the
        // cold path this flag exists to AVOID — and the run read as the
        // warm one. The 2 s stays as the earliest moment; the route then
        // waits for the inbox to be the active stack's root, on screen
        // with nothing pushed over it, with a list table showing rows —
        // and prints GAVE UP if it never is (pair with `-open-messages`
        // or `-select-tab 1`: from another tab there is no list to wait
        // for, and the push would not be the tap-a-row path anyway).
        if let rawID = LaunchArgument.openConversationSettled.value(in: arguments) {
            let id = ConversationID(rawID)
            let router = container.router
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak tabCoordinator] in
                QAWait.until("-open-conversation-settled \(id.rawValue): a loaded Messages list", {
                    guard let stack = tabCoordinator?.activeNavigationController,
                          let inbox = stack.viewControllers.first as? MessagesInboxCategorySelecting,
                          stack.topViewController === inbox,
                          stack.transitionCoordinator == nil,
                          let window = inbox.viewIfLoaded?.window else { return false }
                    // A list surface with rows actually on screen: its
                    // table is shown only once the skeleton is swapped
                    // for content, and the pager keeps its other pages
                    // off the window's bounds.
                    func hasVisibleRows(_ view: UIView) -> Bool {
                        if let table = view as? UITableView, !table.isHidden,
                           !table.visibleCells.isEmpty,
                           table.convert(table.bounds, to: window).intersects(window.bounds) {
                            return true
                        }
                        return view.subviews.contains { !$0.isHidden && hasVisibleRows($0) }
                    }
                    return hasVisibleRows(inbox.view)
                }) {
                    router.route(to: .conversation(id))
                }
            }
        }
        if let id = LaunchArgument.messageUser.value(in: arguments) {
            container.router.route(to: .messageUser(ProfileID(id), stub: nil))
        }
        // `-auto-pop [seconds]` pops the active stack — pairs with
        // the `-open-*` args above to verify pop-side behavior (nav chrome,
        // tab bar restoration) since taps can't be injected in-sim.
        // ⚠️ The delay is a parameter because 2.5s is not always enough to
        // be ON the pushed screen long enough for it to DO anything. A
        // thread marks its conversation read once its messages have loaded;
        // popped half a second after being pushed it never gets that far,
        // and the list underneath looks unchanged for a reason that has
        // nothing to do with the code under test.
        if LaunchArgument.autoPop.isPassed(in: arguments) {
            let delay = LaunchArgument.autoPop.doubleValue(in: arguments) ?? 2.5
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak tabCoordinator] in
                tabCoordinator?.activeNavigationController?.topViewController?.closeScreen()
            }
        }
        #endif
    }

    /// The launch's own routes (`applyLaunchArguments`, a tapped notification)
    /// run right after `setRoot`: looked at once they have. Any other first
    /// screen than the map is ready as it is.
    private func whenFirstScreenIsDrawn(_ ready: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { [weak self] in
            let first = self?.mainTabCoordinator?.activeNavigationController?.topViewController
            guard let map = first as? any MapLaunchDrawing else { return ready() }
            map.whenMapIsDrawn(ready)
        }
    }

    private func setRoot(_ viewController: UIViewController) {
        ScreenGroundRule.current.dress(viewController) // a window's root stands on its ground (#2901)
        guard window.rootViewController != nil, !(window.rootViewController is LaunchViewController) else {
            let launch = window.rootViewController as? LaunchViewController
            // Laid out at once, as the dissolve below does: a launch route
            // (`applyLaunchArguments`, a tapped notification) pushes right
            // after this, and a shell still at 0×0 hands the pushed screen a
            // zero width — a profile's header never converged there, and the
            // app hung on the launch spinner (#1633).
            UIView.performWithoutAnimation {
                window.rootViewController = viewController
                window.layoutIfNeeded()
            }
            // The launch screen fades out over the shell (#1812) once the map
            // the app opens on is drawn (#3196).
            if let launch, viewController === mainTabCoordinator?.rootViewController {
                launch.handsOver()
                LaunchCurtain.lift(launch.view, over: window, owner: launch) { [weak self] ready in
                    self?.whenFirstScreenIsDrawn(ready)
                }
            }
            return
        }
        // ⚠️ THE SWAP RUNS INSIDE `performWithoutAnimation`, for the reason
        // `UINavigationController.crossDissolve` states: a `UIView.transition`
        // block is an animation block, and the new root's first layout inside
        // it animates every subview from a zero frame — the whole shell
        // unfolding from the top-left corner behind the dissolve. The dissolve
        // is the container's transition and survives animations being disabled
        // for the block; the implicit frame animations do not. Laid out in the
        // same breath so nothing of the first pass is left for a later block.
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
            UIView.performWithoutAnimation {
                self.window.rootViewController = viewController
                self.window.layoutIfNeeded()
            }
        }
    }
}

/// Shown only for the instant between scene connection and the first auth
/// state emission (a local keychain read) — or, under `-mock-auto-login`, for
/// the fixture login round trip, which it covers rather than flashing the login
/// form on the way past.
final class LaunchViewController: UIViewController {
    /// ⚠️ THE LAUNCH SCREEN'S TWIN (`Launch.storyboard`, the owner,
    /// 2026-10-27): the same logo, the same 120 pt, at the centre of the same
    /// ground — the pages' own (`Surface.page`) — so iOS's static screen hands
    /// over to this one without a seam.
    ///
    /// The logo is the icon itself (#2340): the owner's renders, light and
    /// dark, in `LaunchIcon` — iOS zooms the app out of its home-screen icon,
    /// and the same icon in the middle makes that one motion. The asset
    /// follows the appearance, as the storyboard's does. Its rounded corners
    /// are the render's transparency: nothing is masked here.
    static let logoSide: CGFloat = 120
    /// The launch picture's asset (#2340). A new name, not `LaunchLogo`:
    /// iOS replays a cached snapshot of the launch screen in its zoom, and an
    /// update that swapped the picture inside the same asset kept showing the
    /// old one.
    static let logoAsset = "LaunchIcon"
    /// A loader under the logo only for a wait worth saying: the keychain read
    /// this covers is usually gone well before.
    static let loaderDelay: TimeInterval = 1

    private let loader = AppLoaderView(size: .medium)
    /// The kit's gate (#1768) at the launch screen's own, longer grace.
    private lazy var loaderGate = LoaderGate(loader: loader, grace: Self.loaderDelay)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Surface.page

        let logo = UIImageView(image: UIImage(named: Self.logoAsset))
        logo.contentMode = .scaleAspectFit
        logo.constrain(in: view) { parent in
            logo.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            logo.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
            logo.widthAnchor.constraint(equalToConstant: Self.logoSide)
            logo.heightAnchor.constraint(equalToConstant: Self.logoSide)
        }
        loader.hidesWhenStopped = true
        loader.constrain(in: view) { parent in
            loader.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            loader.topAnchor.constraint(equalTo: logo.bottomAnchor, constant: 32)
        }
        loaderGate.begin()
    }

    /// The shell is in: a loader not up yet never comes, for what is left of
    /// the wait (`LaunchCurtain.longestHold`).
    func handsOver() {
        if !loaderGate.isShowing { loaderGate.cancel() }
    }
}

/// Hosts the sign-in flow as the presented sheet, and reports when it is gone
/// for any reason — the one place every dismissal passes through.
private final class SignInSheetContainer: UIViewController {
    private let content: UIViewController
    private let onDismissed: () -> Void

    init(content: UIViewController, onDismissed: @escaping () -> Void) {
        self.content = content
        self.onDismissed = onDismissed
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(content)
        content.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content.view)
        NSLayoutConstraint.activate([
            content.view.topAnchor.constraint(equalTo: view.topAnchor),
            content.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        content.didMove(toParent: self)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { onDismissed() }
    }

    /// The flow decides whether a swipe may close the sheet (#1811): once a
    /// code was sent, it asks first.
    override var isModalInPresentation: Bool {
        get { content.isModalInPresentation }
        set {}
    }
}
