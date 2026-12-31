@testable import Feed
import DesignSystem
import Testing
import ThreadKit
import UIKit

/// The reader's own bar (#3160): the composer's height and margins, over the
/// stack's screens, coming and going with the screen.
@MainActor
struct SnapReaderBarTests {
    private final class PhoneWindow: UIWindow {
        var indicator: CGFloat = 34
        override var safeAreaInsets: UIEdgeInsets { UIEdgeInsets(top: 0, left: 0, bottom: indicator, right: 0) }
    }

    @MainActor
    private struct Stage {
        let window: PhoneWindow
        let bar = SnapReaderBar()
        let field = StretchedBarLabel(title: "Add a comment…", ink: .label) {}
        let end = UIView()

        init(indicator: CGFloat = 34, width: CGFloat = 440) {
            window = PhoneWindow(frame: CGRect(x: 0, y: 0, width: width, height: 800))
            window.indicator = indicator
            window.isHidden = false
            field.drawnScale = SnapReaderBar.fit
            field.stretches = true
            NSLayoutConstraint.activate([
                end.widthAnchor.constraint(equalToConstant: 48), end.heightAnchor.constraint(equalToConstant: 36),
            ])
            let page = UIView(frame: window.bounds)
            window.addSubview(page)
            bar.stand(in: page)
            bar.setItems(
                [UIBarButtonItem(customView: field), .fixedSpace(12), UIBarButtonItem(customView: end)], animated: false
            )
        }

        /// The glass around `item`, once the bar has drawn it: its first ancestor
        /// taller than it. Drawn, so in the window's points.
        func glass(of item: UIView) async -> CGRect? {
            for _ in 0..<100 {
                window.layoutIfNeeded()
                var node = item.superview
                while let view = node, view !== bar {
                    if view.bounds.height > item.bounds.height + 0.5 { return view.convert(view.bounds, to: window) }
                    node = view.superview
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return nil
        }
    }

    // MARK: - Its place

    @Test(arguments: [(CGFloat(34), CGFloat(440)), (34, 390), (0, 375), (0, 320)])
    func theBarStandsWhereAComposerDoes(_ indicator: CGFloat, _ width: CGFloat) {
        let stage = Stage(indicator: indicator, width: width)
        defer { stage.window.isHidden = true }
        stage.window.layoutIfNeeded()
        let has = indicator > 0
        let frame = stage.bar.convert(stage.bar.bounds, to: stage.window)
        #expect(abs(frame.height - ComposerPlace.height) < 0.5, "\(frame)")
        #expect(abs(800 - frame.maxY - ComposerPlace.restingBottom(hasIndicator: has)) < 0.5, "\(frame)")
        let side = SnapReaderBar.ownMargin * SnapReaderBar.fit
        #expect(abs(frame.minX + side - ComposerPlace.restingSide(hasIndicator: has)) < 0.5, "\(frame)")
        #expect(abs(frame.midX - width / 2) < 0.5, "\(frame)")
    }

    /// The page's foot is drawn for glass `toolbarGlassDrop` under its safe area,
    /// indicator or not. Its top alone: UIKit draws a lone item's glass 44 pt high
    /// in a test's window, 48 in the app.
    @Test(arguments: [CGFloat(34), 0])
    func theGlassStandsWhereThePageExpectsIt(_ indicator: CGFloat) async throws {
        let stage = Stage(indicator: indicator)
        defer { stage.window.isHidden = true }
        let glass = try #require(await stage.glass(of: stage.end), "no glass around the item")
        let safeLine: CGFloat = 800 - indicator - SnapToolbarZone.height(indicator: indicator)
        #expect(abs(glass.minY - safeLine - SnapActionColumn.glassBelowMargins(breathApplied: false)) < 1, "\(glass)")
    }

    // MARK: - Coming and going

    @Test func itComesWithTheWayAndLeavesWithIt() {
        let bar = Stage().bar
        let push = HeldTransition()
        bar.show(true, with: push)
        #expect(bar.alpha < 0.01, "there before the way began")
        push.run(cancelled: false)
        #expect(bar.alpha > 0.99)
        bar.show(false, with: nil)
        #expect(bar.alpha < 0.01, "a tab switch leaves it")
        bar.show(true, with: nil)
        #expect(bar.alpha > 0.99)
    }

    /// Held by a finger, it leaves as the grab begins, not with the way (filmed:
    /// it stood over the tab bar coming back), and a grab given up brings it back.
    @Test(arguments: [true, false])
    func aHeldCloseTakesItAwayAtOnce(givenUp: Bool) {
        let bar = Stage().bar
        let close = HeldTransition()
        #expect(close.isInteractive, "the premise: a finger holds it")
        bar.show(false, with: close)
        #expect(bar.alpha < 0.01, "it waits for the way")
        if givenUp {
            // UIKit has the screen appear again before the way's end.
            close.isCancelled = true
            bar.show(true, with: close)
        }
        close.run(cancelled: givenUp)
        #expect(givenUp ? bar.alpha > 0.99 : bar.alpha < 0.01)
    }

    /// Back from the profile, let go before the end: UIKit has the reader
    /// appear, then disappear again out of the same way, given up.
    @Test func aReturnGivenUpLeavesTheProfilesBarAlone() {
        let bar = Stage().bar
        bar.show(false, with: nil)
        let back = HeldTransition()
        bar.show(true, with: back)
        #expect(bar.alpha < 0.01, "it comes with the way")
        back.isCancelled = true
        bar.show(false, with: back)
        #expect(bar.alpha < 0.01)
        back.run(cancelled: true)
        #expect(bar.alpha < 0.01, "it stands over the profile's own bar")
    }

    /// Beside its items, a touch is the page's.
    @Test func onlyItsItemsTakeTouches() async throws {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let glass = try #require(await stage.glass(of: stage.end))
        let inside = stage.bar.convert(CGPoint(x: glass.midX, y: glass.midY), from: stage.window)
        let ends = [glass.minX + 2, glass.maxX - 2].map {
            stage.bar.convert(CGPoint(x: $0, y: glass.midY), from: stage.window)
        }
        #expect(stage.bar.hitTest(inside, with: nil) != nil)
        #expect(stage.bar.hitTest(CGPoint(x: 2, y: 24), with: nil) == nil)
        // As on iOS 26, where one view of UIKit's covers the whole bar.
        let cover = UIView(frame: stage.bar.bounds)
        stage.bar.addSubview(cover)
        #expect(stage.bar.hitTest(inside, with: nil) === cover)
        for end in ends { #expect(stage.bar.hitTest(end, with: nil) === cover, "the glass's end: \(end)") }
        #expect(stage.bar.hitTest(CGPoint(x: 2, y: 24), with: nil) == nil)
    }
}

/// A way a finger holds, run by the test: what goes alongside, then its end.
@MainActor
private final class HeldTransition: NSObject, UIViewControllerTransitionCoordinator {
    private typealias Step = (any UIViewControllerTransitionCoordinatorContext) -> Void
    private var alongside: [Step] = []
    private var ends: [Step] = []
    private let container = UIView()
    var isCancelled = false

    func run(cancelled: Bool) {
        alongside.forEach { $0(self) }
        isCancelled = cancelled
        ends.forEach { $0(self) }
    }

    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        animation.map { alongside.append($0) }
        completion.map { ends.append($0) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        animate(alongsideTransition: animation, completion: completion)
    }

    func notifyWhenInteractionEnds(
        _ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void
    ) {}
    func notifyWhenInteractionChanges(
        _ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void
    ) {}

    var isAnimated: Bool { true }
    var presentationStyle: UIModalPresentationStyle { .none }
    var initiallyInteractive: Bool { true }
    var isInterruptible: Bool { false }
    var isInteractive: Bool { true }
    var transitionDuration: TimeInterval { 0.35 }
    var percentComplete: CGFloat { 0 }
    var completionVelocity: CGFloat { 1 }
    var completionCurve: UIView.AnimationCurve { .easeInOut }
    var containerView: UIView { container }
    var targetTransform: CGAffineTransform { .identity }
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
