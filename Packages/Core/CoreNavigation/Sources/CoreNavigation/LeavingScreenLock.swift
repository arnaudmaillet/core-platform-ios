import ObjectiveC
import UIKit

/// THE SCREEN CONTRACT (#3042): a screen that is being left takes no gesture
/// and no touch while the screen coming in is driven or animated.
///
/// ⚠️ WHY ONE LOCK, HERE. The interactive push (`SwipeStageArbiter` →
/// `InteractivePushDriver`) recognises alongside every other gesture, and
/// freezing what must not move was left to each screen. Only the post page
/// froze its pager; the text page's Popular/Recent pager and the
/// conversation's list kept moving under the finger that pushed the profile
/// (the owner's two recordings, 2026-12-19). A new screen got the bug by
/// default. The contract now holds in the ONE place that starts the
/// transition, and no screen writes code for it.
///
/// Held on a screen, the lock:
/// - cancels every gesture in flight in the screen's view, the ones it was
///   told to spare excepted (the pan driving the transition);
/// - stops every scroll's drag or coast where it stands (a view past its
///   edge, or a pager between two pages, is left to settle home);
/// - takes every new touch, a second finger included, on a shield over the
///   screen, and holds the screen view's own recognisers off.
///
/// ⚠️ **A TOKEN, GIVEN BACK ON EVERY PATH**, as `InteractivePushDriver`'s
/// delegate lease is (#1525): `release()` (idempotent), the token's end (the
/// driver gone mid-drag), and the safety net — when the screen appears again
/// (`viewDidAppear`), every lock still held on it is released
/// (`installSafetyNet`). A missed path can never leave a screen frozen.
///
/// Interaction is ON by default: nothing is set on a screen until a lock is
/// taken, and a screen's own `init` never has to turn anything back on.
@MainActor
public enum LeavingScreenLock {
    /// A held lock. Released by `release()`, or when the token ends.
    @MainActor
    public final class Token {
        let state: LockState

        init(state: LockState) {
            self.state = state
        }

        /// Whether the lock still holds.
        public var isHeld: Bool { state.isHeld }

        /// Gives the screen its gestures and touches back. Idempotent.
        public func release() { state.release() }

        deinit {
            let state = state
            if Thread.isMainThread {
                MainActor.assumeIsolated { state.release() }
            } else {
                Task { @MainActor in state.release() }
            }
        }
    }

    /// Locks `screen` for a transition that leaves it. `sparing`: the
    /// recognisers that drive the transition, left running.
    ///
    /// The safety net is installed first (`installSafetyNet`), so a screen
    /// locked by any transition is released when it appears again.
    public static func hold(_ screen: UIViewController, sparing: [UIGestureRecognizer] = []) -> Token {
        installSafetyNet(on: screen)
        let state = LockState(screen: screen, sparing: sparing)
        registry(of: screen).add(state)
        state.engage()
        return Token(state: state)
    }

    /// Whether any lock holds `screen`.
    public static func isHeld(on screen: UIViewController) -> Bool {
        existingRegistry(of: screen)?.isHeld ?? false
    }

    /// Releases every lock held on `screen`: the safety net's answer.
    public static func releaseAll(on screen: UIViewController) {
        existingRegistry(of: screen)?.releaseAll()
    }

    /// Installs, once, the safety net on `screen`: an invisible child whose
    /// `viewDidAppear` — forwarded by UIKit with its parent's — releases every
    /// lock still held on it. Install it before the screen first appears
    /// (`SwipeStageArbiter.install` does): a child added to a screen on show
    /// gets its appearance at once.
    ///
    /// ⚠️ NEVER ON A CONTAINER: a tab bar controller's children are its tabs,
    /// a stack's its screens. Those get no net; their content screens do.
    public static func installSafetyNet(on screen: UIViewController) {
        guard !Self.isContainer(screen),
              !screen.children.contains(where: { $0 is LeavingScreenSafetyNet }) else { return }
        let net = LeavingScreenSafetyNet()
        net.isInstalling = true
        screen.addChild(net)
        screen.view.addSubview(net.view)
        net.didMove(toParent: screen)
        net.isInstalling = false
    }

    /// A shield over `container`, topmost, for a transition that holds the
    /// screen it leaves inside its own container: a touch stops there. The
    /// caller removes it on every outcome.
    package static func installShield(in container: UIView) -> UIView {
        let shield = LeavingScreenShield(frame: container.bounds)
        container.addSubview(shield)
        return shield
    }

    private static func isContainer(_ screen: UIViewController) -> Bool {
        screen is UINavigationController || screen is UITabBarController
            || screen is UISplitViewController || screen is UIPageViewController
    }

    // MARK: - Registry

    private static var registryKey: UInt8 = 0

    private static func existingRegistry(of screen: UIViewController) -> LockRegistry? {
        objc_getAssociatedObject(screen, &registryKey) as? LockRegistry
    }

    private static func registry(of screen: UIViewController) -> LockRegistry {
        if let existing = existingRegistry(of: screen) { return existing }
        let registry = LockRegistry()
        objc_setAssociatedObject(screen, &registryKey, registry, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return registry
    }

    // MARK: - Stopping what moves

    /// Cancels every gesture in flight below `view` (not `view`'s own), the
    /// spared ones excepted: a recogniser cycled off and on cancels what it
    /// was tracking, and hears only the NEXT touch.
    static func cancelGestures(under view: UIView, sparing: [ObjectIdentifier] = []) {
        var pending = view.subviews
        while let current = pending.popLast() {
            for recognizer in current.gestureRecognizers ?? []
            where recognizer.isEnabled && !sparing.contains(ObjectIdentifier(recognizer)) {
                recognizer.isEnabled = false
                recognizer.isEnabled = true
            }
            pending.append(contentsOf: current.subviews)
        }
    }

    /// Stops a screen covered by something coming in that holds its touches
    /// itself (a drawer's dim): its gestures in flight are cancelled, its
    /// scrolls stop where they stand.
    public static func stopMotion(in screen: UIViewController) {
        guard let view = screen.viewIfLoaded else { return }
        cancelGestures(under: view)
        for recognizer in view.gestureRecognizers ?? [] where recognizer.isEnabled {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
        haltScrolling(in: view)
    }

    /// Stops every scroll view under `root` where it stands: its drag is
    /// cancelled by the caller (the lock cycles every recogniser), and a coast
    /// or an animated scroll ends by re-setting its offset without animation.
    ///
    /// ⚠️ NOT A VIEW PAST ITS EDGE, NOR A PAGER BETWEEN TWO PAGES: frozen
    /// there, it would stay out of place until the next touch. Those settle
    /// home on their own, the lesser movement — and the screen is "back as it
    /// was" after a cancelled push (#3042).
    static func haltScrolling(in root: UIView) {
        var pending = [root]
        while let view = pending.popLast() {
            if let scroll = view as? UIScrollView, scroll.isDragging || scroll.isDecelerating || scroll.isTracking,
               Self.restsInPlace(scroll) {
                scroll.setContentOffset(scroll.contentOffset, animated: false)
            }
            pending.append(contentsOf: view.subviews)
        }
    }

    /// Whether `scroll`'s offset is one it may rest at: inside its range and,
    /// for a paging view, on a page.
    static func restsInPlace(_ scroll: UIScrollView) -> Bool {
        let inset = scroll.adjustedContentInset
        let offset = scroll.contentOffset
        let minimumX = -inset.left
        let minimumY = -inset.top
        let maximumX = max(minimumX, scroll.contentSize.width + inset.right - scroll.bounds.width)
        let maximumY = max(minimumY, scroll.contentSize.height + inset.bottom - scroll.bounds.height)
        guard (minimumX...maximumX).contains(offset.x), (minimumY...maximumY).contains(offset.y) else { return false }
        guard scroll.isPagingEnabled else { return true }
        return Self.isOnPage(offset.x, page: scroll.bounds.width) && Self.isOnPage(offset.y, page: scroll.bounds.height)
    }

    private static func isOnPage(_ offset: CGFloat, page: CGFloat) -> Bool {
        guard page > 0 else { return true }
        let remainder = offset.truncatingRemainder(dividingBy: page)
        return abs(remainder) < 0.5 || abs(page - abs(remainder)) < 0.5
    }
}

/// The touches a locked screen would take: one view over the screen's
/// content, with no recogniser of its own. A type so a test can name it.
package final class LeavingScreenShield: UIView {
    override package init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// The safety net: a child with an invisible view, told of its parent's
/// appearances by UIKit.
final class LeavingScreenSafetyNet: UIViewController {
    override func loadView() {
        let view = UIView(frame: .zero)
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        self.view = view
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
        debugAppearances += 1
        #endif
        guard let parent, !isInstalling else { return }
        LeavingScreenLock.releaseAll(on: parent)
    }

    /// ⚠️ ITS OWN ARRIVAL IS NOT ITS PARENT'S: a child added to a screen on
    /// show is told it appeared at once, and the lock it is installed for
    /// must not go with that (`installSafetyNet`).
    var isInstalling = false

    #if DEBUG
    /// How many times it was told it appeared. Tests.
    var debugAppearances = 0
    #endif
}

/// The locks held on one screen.
@MainActor
final class LockRegistry {
    private struct Entry {
        weak var state: LockState?
    }

    private var entries: [Entry] = []

    func add(_ state: LockState) {
        entries.removeAll { $0.state == nil || $0.state?.isHeld == false }
        entries.append(Entry(state: state))
    }

    var isHeld: Bool { entries.contains { $0.state?.isHeld == true } }

    func releaseAll() {
        let held = entries.compactMap(\.state)
        entries.removeAll()
        held.forEach { $0.release() }
    }
}

/// One lock's effects, and how to undo them.
@MainActor
final class LockState {
    private weak var screen: UIViewController?
    private let sparing: [ObjectIdentifier]
    /// The screen view's own recognisers, held off while the lock lasts.
    private var heldOff: [HeldRecognizer] = []
    private weak var shield: LeavingScreenShield?
    private(set) var isHeld = false

    init(screen: UIViewController, sparing: [UIGestureRecognizer]) {
        self.screen = screen
        self.sparing = sparing.map(ObjectIdentifier.init)
    }

    func engage() {
        guard !isHeld, let view = screen?.viewIfLoaded else { return }
        isHeld = true
        LeavingScreenLock.cancelGestures(under: view, sparing: sparing)
        // The screen view's own recognisers would still hear a touch on the
        // shield, its child: those stay off until the release.
        for recognizer in view.gestureRecognizers ?? [] where recognizer.isEnabled && !spares(recognizer) {
            recognizer.isEnabled = false
            heldOff.append(HeldRecognizer(value: recognizer))
        }
        LeavingScreenLock.haltScrolling(in: view)
        let shield = LeavingScreenShield(frame: view.bounds)
        view.addSubview(shield)
        self.shield = shield
    }

    func release() {
        guard isHeld else { return }
        isHeld = false
        shield?.removeFromSuperview()
        shield = nil
        let scrollView = screen?.viewIfLoaded as? UIScrollView
        for recognizer in heldOff.compactMap(\.value) where !recognizer.isEnabled {
            // A scroll view decides its own pan: a screen that turned its
            // scrolling off meanwhile keeps it off.
            if let scrollView, recognizer === scrollView.panGestureRecognizer, !scrollView.isScrollEnabled { continue }
            recognizer.isEnabled = true
        }
        heldOff.removeAll()
    }

    private func spares(_ recognizer: UIGestureRecognizer) -> Bool {
        sparing.contains(ObjectIdentifier(recognizer))
    }

    #if DEBUG
    var debugShield: UIView? { shield }
    #endif
}

/// A recogniser the lock holds off, weakly.
private struct HeldRecognizer {
    weak var value: UIGestureRecognizer?
}
