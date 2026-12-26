import Testing
import UIKit
@testable import DesignSystem

/// A screen's bottom edge (#2947, the owner 2026-12-15): each screen
/// declares how far up the blur at its foot reaches (`BottomEdgeDeclaring`,
/// `.standard` by default); the stack applies it as it pushes, pops and
/// appears. Behind a view, the screen gets a band of its own there, which
/// tracks the view, and the stack's band goes — alongside the transition,
/// and back if it is cancelled.
///
/// ⚠️ Each test that needs a window on screen hosts its OWN and takes it
/// down before returning (`visible-window-suite-release-crash`).
@MainActor
struct ScreenBottomEdgeTests {

    // MARK: The declaration

    @Test func aScreenThatStatesNothingIsStandard() {
        #expect(UIViewController().declaredBottomEdge.isStandard)
        #expect(!Behind().declaredBottomEdge.isStandard)
    }

    // MARK: The stack applies it

    @Test func aStandardScreenKeepsTheStacksWholeBand() {
        hosting { window in
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            let band = BottomEdgeBlurView.install(in: stack)
            window.rootViewController = stack
            stack.pushViewController(UIViewController(), animated: false)
            window.layoutIfNeeded()
            #expect(band.strength == 1)
            #expect(band.drawnHeight == BottomEdgeBlurView.bandHeight(in: window), "the status band's height, as before")
        }
    }

    /// Behind a view: a band of its own there, from the screen's foot to the
    /// margin above the view, and the stack's band at nothing.
    @Test func aScreenBehindAViewGetsItsOwnBandThere() throws {
        try hosting { window in
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            let band = BottomEdgeBlurView.install(in: stack)
            window.rootViewController = stack
            let screen = Behind()
            stack.pushViewController(screen, animated: false)
            window.layoutIfNeeded()
            #expect(band.strength == 0)
            let own = try #require(screen.row.subviews.first as? BottomEdgeBlurView, "the view's bottom subview")
            let frame = own.convert(own.bounds, to: screen.view)
            #expect(abs(frame.minY - (screen.row.frame.minY - Behind.margin)) < 0.5)
            #expect(abs(frame.maxY - screen.view.bounds.maxY) < 0.5)
            #expect(abs(frame.width - screen.view.bounds.width) < 0.5)
            #expect(own.drawnHeight == own.bounds.height)
            #expect(own.strength == 1)
        }
    }

    /// A bar of the screen's own at its foot (#3160): the stack's band, over
    /// the screens, goes; it is back when the bar leaves, asked for or not.
    @Test func aScreenWithItsOwnBarHasNoBandOverIt() {
        hosting { window in
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            let band = BottomEdgeBlurView.install(in: stack)
            window.rootViewController = stack
            let screen = Barred()
            stack.pushViewController(screen, animated: false)
            window.layoutIfNeeded()
            #expect(band.strength == 0 && !screen.declaredBottomEdge.isStandard)
            screen.hasBar = false
            screen.setNeedsBottomEdgeUpdate()
            #expect(band.strength == 1, "no bar left: the stack's band")
            screen.hasBar = true
            stack.pushViewController(UIViewController(), animated: false)
            screen.setNeedsBottomEdgeUpdate()
            #expect(band.strength == 1, "a screen underneath took the band")
            stack.popViewController(animated: false)
            #expect(band.strength == 0)
        }
    }

    /// The band tracks the view: it moves with it, and it hides with it.
    @Test func theOwnBandTracksTheView() throws {
        try hosting { window in
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            BottomEdgeBlurView.install(in: stack)
            window.rootViewController = stack
            let screen = Behind()
            stack.pushViewController(screen, animated: false)
            window.layoutIfNeeded()
            let own = try #require(screen.row.subviews.first as? BottomEdgeBlurView)
            screen.rowTop.constant -= 49
            screen.view.layoutIfNeeded()
            let frame = own.convert(own.bounds, to: screen.view)
            #expect(abs(frame.minY - (screen.row.frame.minY - Behind.margin)) < 0.5, "up with the view")
            #expect(abs(frame.maxY - screen.view.bounds.maxY) < 0.5, "still down to the foot")
            screen.row.isHidden = true
            #expect(own.isHidden || own.superview?.isHidden == true, "hidden with it")
        }
    }

    /// A push over it brings the stack's band back, the pop takes it away
    /// again — and the screen keeps ONE band of its own.
    @Test func aPushOverItBringsTheStacksBandBackAndThePopTakesItAway() {
        hosting { window in
            let screen = Behind()
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            let band = BottomEdgeBlurView.install(in: stack)
            window.rootViewController = stack
            stack.pushViewController(screen, animated: false)
            #expect(band.strength == 0)
            stack.pushViewController(UIViewController(), animated: false)
            #expect(band.strength == 1, "pushed: standard")
            _ = stack.popViewController(animated: false)
            #expect(band.strength == 0, "popped back")
            #expect(screen.row.subviews.filter { $0 is BottomEdgeBlurView }.count == 1)
        }
    }

    /// Alongside the transition: nothing before it runs, the declaration's
    /// strength once it lands, the old one back if it is let go.
    @Test func itFollowsTheTransitionAndComesBackIfItIsCancelled() {
        let screen = Behind()
        screen.loadViewIfNeeded()
        let band = BottomEdgeBlurView()
        let landing = FakeTransition()
        band.follow(screen, alongside: landing)
        #expect(band.strength == 1)
        landing.run(cancelled: false)
        #expect(band.strength == 0)
        let letGo = FakeTransition()
        band.follow(UIViewController(), alongside: letGo)
        letGo.run(cancelled: true)
        #expect(band.strength == 0)
    }

    /// ⚠️ A post dragged closed on the map leaves UIKit's fade stopped on the
    /// band (2026-12-26). The band fades out from where it is drawn as the
    /// finger commits, or at the landing if no release was heard, once; let
    /// go, it is whole again. A fade that still runs, the system's swipe
    /// back, is left to UIKit.
    @Test(arguments: [FadeEnd.release, .landing, .letGo, .swipeBack])
    func aFadeUIKitLeavesBehindEndsHere(_ end: FadeEnd) async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.makeKeyAndVisible()
        let band = BottomEdgeBlurView(), screen = Behind()
        defer {
            band.removeFromSuperview()
            window.isHidden = true
        }
        window.addSubview(band)
        band.frame = window.bounds
        screen.loadViewIfNeeded()
        let layer = band.edgeScrollView.layer
        let transition = FakeTransition()
        band.follow(screen, alongside: transition)
        transition.animations.forEach { $0(transition) }
        let left = CABasicAnimation(keyPath: "opacity")
        (left.fromValue, left.toValue, left.duration, left.speed) = (0.8, 0, 0.35, 0)
        left.fillMode = .both
        left.isRemovedOnCompletion = false
        layer.add(left, forKey: "opacity")
        CATransaction.flush()
        try #require(abs((layer.presentation()?.opacity ?? 0) - 0.8) < 0.01)
        if end == .swipeBack {
            left.speed = 1
            layer.add(left, forKey: "opacity")
        }

        let fades: [TimeInterval]
        if end == .release || end == .swipeBack {
            transition.release()
            // Read in the turn right behind the release's: a busy suite can
            // resume a test long after a 0.22 s fade is over.
            fades = await withCheckedContinuation { read in
                DispatchQueue.main.async { read.resume(returning: Self.fades(on: layer)) }
            }
        } else {
            transition.run(cancelled: end == .letGo)
            fades = Self.fades(on: layer)
        }
        #expect(band.strength == (end == .letGo ? 1 : 0))
        let expected: [TimeInterval] = switch end {
        case .letGo: []
        case .swipeBack: [left.duration]
        case .release, .landing: [AppearMotion.fadeDuration]
        }
        #expect(fades == expected)
    }

    private static func fades(on layer: CALayer) -> [TimeInterval] {
        (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0)?.duration }
    }

    enum FadeEnd: Sendable { case release, landing, letGo, swipeBack }

    /// A view not yet in the screen gets no band, and the stack keeps its own.
    @Test func aViewOutsideTheScreenKeepsTheStandardBand() {
        let screen = Behind(addsRow: false)
        let band = BottomEdgeBlurView()
        band.follow(screen, alongside: nil)
        #expect(band.strength == 1)
        #expect(screen.row.subviews.isEmpty)
    }

    /// Behind a view, UIKit sizes the effect to the view; the margin lifts it
    /// by a stretch about the foot: the band's reach over the view's own.
    @Test func theMarginIsAStretchAboutTheFoot() {
        #expect(abs(BottomEdgeBlurView.stretch(reach: 195, margin: 32) - 195.0 / 163.0) < 0.0001)
        #expect(BottomEdgeBlurView.stretch(reach: 163, margin: 0) == 1, "no margin: UIKit's own height")
        #expect(BottomEdgeBlurView.stretch(reach: 0, margin: 16) == 0, "no reach: nothing drawn")
        #expect(BottomEdgeBlurView.stretch(reach: 10, margin: 16) == 1, "a margin past the reach is ignored")
    }

    /// The strength is the effect's opacity, within 0…1.
    @Test func theStrengthIsTheEffectsOpacity() {
        let band = BottomEdgeBlurView()
        band.strength = 0.3
        #expect(abs(band.edgeScrollView.alpha - 0.3) < 0.0001)
        band.strength = 2
        #expect(band.strength == 1)
    }

    // MARK: Helpers

    /// A window on screen, taken down at the end.
    private func hosting(_ body: (UIWindow) throws -> Void) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.makeKeyAndVisible()
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try body(window)
    }
}

/// A screen whose own bar wears its bottom edge, while it has one.
@MainActor
private final class Barred: UIViewController, BottomEdgeDeclaring {
    var hasBar = true
    var bottomEdge: ScreenBottomEdge { hasBar ? .underOwnBar : .standard }
}

/// A screen whose bottom edge reaches behind its row.
@MainActor
private final class Behind: UIViewController, BottomEdgeDeclaring {
    static let margin: CGFloat = 16
    let row = UIView()
    private(set) var rowTop: NSLayoutConstraint!
    private let addsRow: Bool

    init(addsRow: Bool = true) {
        self.addsRow = addsRow
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var bottomEdge: ScreenBottomEdge { .behind(row, margin: Self.margin) }

    override func viewDidLoad() {
        super.viewDidLoad()
        guard addsRow else { return }
        row.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(row)
        rowTop = row.topAnchor.constraint(equalTo: view.topAnchor, constant: 700)
        NSLayoutConstraint.activate([
            rowTop,
            row.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            row.heightAnchor.constraint(equalToConstant: 72)
        ])
    }
}
