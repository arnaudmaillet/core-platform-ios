import UIKit

/// What the rail's stage stands in: iOS's own popover (`ReactionPopover`), as far
/// as the overlay knows it.
@MainActor
protocol ReactionBubble: AnyObject {
    /// It closes by itself: a tap outside, VoiceOver's escape.
    var onWillClose: (() -> Void)? { get set }
    var onDidClose: (() -> Void)? { get set }
    /// Up, or still on its way out.
    var isUp: Bool { get }
    /// All of it, its glass included.
    var container: UIView? { get }

    /// Comes out of `item`, to `frame` of `window`.
    func rise(
        at frame: CGRect, from item: any UIPopoverPresentationControllerSourceItem, on screen: UIViewController,
        in window: UIWindow, style: UIUserInterfaceStyle
    )
    /// At `frame` now, nothing animated.
    func move(to frame: CGRect, in window: UIWindow)
    /// Goes back where it came from, `completion` once it is gone. False when it
    /// was closed or closing already: `completion` is dropped.
    func close(animated: Bool, completion: @escaping () -> Void) -> Bool
}

#if DEBUG
/// The bubble of a package's tests (`debugStandsInTheWindow`), whose host never
/// completes a presentation: the stage stands straight in the window. Closed, it goes
/// a moment later, as UIKit's does (`letGo`, at once).
@MainActor
final class ReactionPlainBubble: ReactionBubble {
    var onWillClose: (() -> Void)?
    var onDidClose: (() -> Void)?
    private(set) var isUp = false
    var container: UIView? { nil }
    private let stage: UIView
    private var completion: (() -> Void)?

    init(stage: UIView) { self.stage = stage }

    func rise(
        at frame: CGRect, from item: any UIPopoverPresentationControllerSourceItem, on screen: UIViewController,
        in window: UIWindow, style: UIUserInterfaceStyle
    ) {
        isUp = true
        window.addSubview(stage)
        move(to: frame, in: window)
    }

    func move(to frame: CGRect, in window: UIWindow) {
        stage.frame = frame
        stage.layoutIfNeeded()
    }

    func close(animated: Bool, completion: @escaping () -> Void) -> Bool {
        guard isUp, self.completion == nil else { return false }
        self.completion = completion
        guard animated else {
            letGo()
            return true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.letGo() }
        return true
    }

    func letGo() {
        guard let completion else { return }
        self.completion = nil
        isUp = false
        completion()
    }
}
#endif
