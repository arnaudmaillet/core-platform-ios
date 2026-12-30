import DesignSystem
import UIKit

/// The bubble the rail and its library stand in: IOS'S OWN POPOVER (#3216, the
/// owner, 2026-12-30: « a l'identique l'effet du menu contextuel natif »).
///
/// UIKit draws the glass and all its motion: the ♥ taken into the bubble, the
/// bubble going back into the ♥, the ♥ coming out of it a little late.
///
/// - ⚠️ **ONLY A BAR BUTTON MORPHS** (filmed, iOS 27.2): from a plain view the
///   same popover shows at once and fades away; `.zoom` from a view only
///   scales. So the ♥ stands in a small clear toolbar of ours, over its own
///   place (`ReactionPopoverHeart`), and the popover comes from that item.
/// - ⚠️ **THE ITEM WEARS THE BAR'S GLASS WHILE IT IS OPEN**: without it the
///   bubble is a strip that shrinks, not a round drop.
/// - **Where it stands** is the margins: exactly round its frame, UIKit has no
///   other place to put it. ⚠️ They count from the safe area (measured), not
///   from the window's edges: from those, the bubble comes short. Set with no
///   animation, at each frame, the bubble follows a finger.
/// - **It can be cut short both ways**, as the native menu (measured, iOS 27.2):
///   closed while it opens, or opened again while it closes, UIKit goes on from
///   where the bubble stands. ⚠️ Its own tap outside misses the start of the
///   opening: ours (`ReactionOutsideTap`) does not.
/// - **UIKit's own drags are off** (`holdStill`): they carry the bubble away
///   whole, where ours fold it into the rail.
@MainActor
final class ReactionPopover: UIViewController, ReactionBubble, UIPopoverPresentationControllerDelegate {
    var onWillClose: (() -> Void)?
    var onDidClose: (() -> Void)?
    private let stage: UIView

    init(stage: UIView) {
        self.stage = stage
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .popover
        popoverPresentationController?.delegate = self
        popoverPresentationController?.permittedArrowDirections = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        stage.frame = view.bounds
        stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stage)
    }

    var isUp: Bool { presentingViewController != nil }
    var container: UIView? { popoverPresentationController?.containerView }

    func rise(
        at frame: CGRect, from item: any UIPopoverPresentationControllerSourceItem, on screen: UIViewController,
        in window: UIWindow, style: UIUserInterfaceStyle
    ) {
        overrideUserInterfaceStyle = style
        popoverPresentationController?.traitOverrides.userInterfaceStyle = style
        popoverPresentationController?.sourceItem = item
        stand(at: frame, in: window)
        screen.present(self, animated: true)
    }

    func close(animated: Bool, completion: @escaping () -> Void) -> Bool {
        closePresentation(animated: animated, completion: completion)
    }

    /// The bubble at `frame` now, with nothing of UIKit's own on the way.
    func move(to frame: CGRect, in window: UIWindow) {
        UIView.performWithoutAnimation {
            stand(at: frame, in: window)
            container?.setNeedsLayout()
            container?.layoutIfNeeded()
        }
    }

    /// Turns UIKit's drags of the bubble off (down, from the edge, a pinch); its
    /// tap outside stays.
    func holdStill() {
        func turnOff(under view: UIView) {
            guard view !== stage else { return }
            for recogniser in view.gestureRecognizers ?? [] where !(recogniser is UITapGestureRecognizer) {
                recogniser.isEnabled = false
            }
            view.subviews.forEach(turnOff)
        }
        container.map(turnOff)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        holdStill()
    }

    /// The bubble at `frame` of `window`; on its way there when it is up.
    private func stand(at frame: CGRect, in window: UIWindow) {
        let safe = window.bounds.inset(by: window.safeAreaInsets)
        popoverPresentationController?.popoverLayoutMargins = UIEdgeInsets(
            top: frame.minY - safe.minY, left: frame.minX - safe.minX,
            bottom: safe.maxY - frame.maxY, right: safe.maxX - frame.maxX
        )
        preferredContentSize = frame.size
    }

    func adaptivePresentationStyle(
        for controller: UIPresentationController, traitCollection: UITraitCollection
    ) -> UIModalPresentationStyle { .none }

    func presentationControllerWillDismiss(_ presentationController: UIPresentationController) { onWillClose?() }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { onDidClose?() }
}

/// A tap outside the bubble, heard by the window from the opening's first frame:
/// UIKit's container takes no touch before it is in, and the page under it would.
/// Whatever else hears the same tap waits for this one, which wins.
@MainActor
final class ReactionOutsideTap: UITapGestureRecognizer, UIGestureRecognizerDelegate {
    /// The bubble, in the window.
    var bubble: (() -> CGRect)?
    var onTap: (() -> Void)?

    init() {
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(tapped))
        delegate = self
    }

    @objc private func tapped() { onTap?() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        bubble?().contains(touch.location(in: nil)) == false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { otherGestureRecognizer is UITapGestureRecognizer }
}

/// The page's ♥ in a bar button's place, for the popover to come out of and go
/// back into: a picture of it over it, the page's own hidden meanwhile.
@MainActor
final class ReactionPopoverHeart {
    let item: UIBarButtonItem
    private let bar = UIToolbar()
    private let picture = UIImageView()
    /// The ♥ coming back, in the page.
    private let echo = UIImageView()
    private let size: (width: NSLayoutConstraint, height: NSLayoutConstraint)
    private let heart: ReactionRailOverlay.PageHeart
    /// Room round the item, for the bar to lay it out as it likes.
    private static let room = CGSize(width: 80, height: 48)

    init(_ heart: ReactionRailOverlay.PageHeart, over screen: UIView, style: UIUserInterfaceStyle) {
        self.heart = heart
        picture.contentMode = .center
        size = (picture.widthAnchor.constraint(equalToConstant: 0), picture.heightAnchor.constraint(equalToConstant: 0))
        size.width.isActive = true
        size.height.priority = .init(999)
        size.height.isActive = true
        item = BarItems.container(id: "reaction-rail.heart", view: picture, ownBackground: true)
        let clear = UIToolbarAppearance()
        clear.configureWithTransparentBackground()
        bar.standardAppearance = clear
        bar.scrollEdgeAppearance = clear
        bar.overrideUserInterfaceStyle = style
        bar.isUserInteractionEnabled = false
        echo.isAccessibilityElement = false
        bar.accessibilityElementsHidden = true
        bar.items = [.flexibleSpace(), item, .flexibleSpace()]
        screen.addSubview(bar)
        refresh()
        heart.show(0)
    }

    /// The ♥ as the page draws it now, over its place.
    func refresh() {
        guard let screen = bar.superview, let image = heart.picture() else { return }
        let place = screen.convert(heart.frame(), from: nil)
        UIView.performWithoutAnimation {
            picture.image = image
            size.width.constant = place.width
            size.height.constant = place.height
            let width = place.width + Self.room.width
            bar.frame = CGRect(
                x: place.midX - width / 2, y: place.midY - Self.room.height / 2, width: width, height: Self.room.height
            )
            bar.layoutIfNeeded()
            guard picture.window != nil else { return }
            // Where the bar put it is the bar's: the bar goes where that is right.
            let centre = picture.convert(CGPoint(x: picture.bounds.midX, y: picture.bounds.midY), to: screen)
            bar.frame.origin.x += place.midX - centre.x
            bar.frame.origin.y += place.midY - centre.y
        }
    }

    /// The bar's glass round it, for the bubble to be a drop.
    func wearGlass() {
        UIView.performWithoutAnimation {
            item.hidesSharedBackground = false
            bar.layoutIfNeeded()
        }
    }

    /// The drop sets off home: its glass clears as it goes.
    func clear() {
        let pace = ReactionPace.glassClears
        UIView.animate(withDuration: pace.over, delay: pace.after, options: [.curveEaseIn, .allowUserInteraction]) {
            self.bar.alpha = pace.to
        }
    }

    /// The ♥ shows under the drop, a little off, away from the `bubble` it comes
    /// from, and goes to its place.
    func comeBack(from bubble: CGRect, moving: Bool) {
        let away = bubble.midY > heart.frame().midY ? -ReactionPace.heartPushed : ReactionPace.heartPushed
        // Not two of them: the drop's own is elsewhere on its way.
        UIView.performWithoutAnimation { picture.alpha = 0 }
        echo.image = picture.image
        heart.place(echo)
        // As much as shows of the drop's own by then: from 0, the ♥ blinks.
        echo.alpha = 0.6
        echo.transform = moving ? CGAffineTransform(translationX: 0, y: away) : .identity
        UIView.animate(withDuration: ReactionPace.glassGoes, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
            self.echo.alpha = 1
        }
        UIView.animate(
            springDuration: ReactionPace.heartRises, bounce: 0, options: .allowUserInteraction,
            animations: { self.echo.transform = .identity },
            completion: { [weak self] _ in self?.settle() }
        )
    }

    /// The page's own ♥ in place of its picture.
    private func settle() {
        guard echo.superview != nil else { return }
        heart.show(1)
        echo.removeFromSuperview()
    }

    /// The drop is on the ♥: its glass goes. ⚠️ The bar stays, unseen, until UIKit
    /// is done with it (`remove`): it says so a second later, long after everything
    /// looks still.
    func land(_ bubble: UIView?, animated: Bool) {
        let change = {
            self.bar.alpha = 0
            // What of the drop UIKit still draws itself.
            bubble?.alpha = 0
        }
        guard animated, echo.superview != nil else {
            change()
            heart.show(1)
            return echo.removeFromSuperview()
        }
        UIView.animate(
            withDuration: ReactionPace.glassGoes, delay: 0,
            options: [.curveEaseIn, .allowUserInteraction, .beginFromCurrentState], animations: change
        )
    }

    func remove() {
        settle()
        bar.removeFromSuperview()
    }
}
