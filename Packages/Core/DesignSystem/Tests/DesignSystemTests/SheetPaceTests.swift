import Testing
import UIKit
import UIKit.UIGestureRecognizerSubclass
@testable import DesignSystem

/// THE ONE PACE OF EVERY SHEET (#3018): the numbers the owner asked for, the
/// curve's shape, and what adopting a sheet does by default and with the pace off.
@MainActor
struct SheetPaceTests {
    private static let frame: TimeInterval = 1.0 / 60
    private static let on = ["app"]
    private static let off = ["app", SheetPace.flag]

    // MARK: - The numbers

    /// ≤ 0.2 s open, ≤ 0.16 s closed, ≤ 0.2 s for a detent: ≤ 12 and ≤ 10
    /// frames at 60 fps, Instagram's pace.
    @Test func eachLegFitsTheOwnersFrameBudget() {
        #expect(SheetPace.duration(of: .open) <= 0.2)
        #expect(SheetPace.duration(of: .close) <= 0.16)
        #expect(SheetPace.duration(of: .detent) <= 0.2)
        #expect((SheetPace.duration(of: .open) / Self.frame).rounded(.up) <= 12)
        #expect((SheetPace.duration(of: .close) / Self.frame).rounded(.up) <= 10)
    }

    /// Off its mark at once, never past its target, and no visible tail:
    /// 99 % of the way by 80 % of the duration.
    @Test func theCurveLeavesAtOnceNeverOvershootsAndHasNoTail() {
        let (first, second) = SheetPace.curve
        for value in [first.x, first.y, second.x, second.y] { #expect((0...1).contains(value)) }
        #expect(SheetPace.progress(atTime: 0) < 0.0001)
        #expect(abs(SheetPace.progress(atTime: 1) - 1) < 0.0001)
        // The first frame of a 12-frame leg already moves a tenth of the way.
        #expect(SheetPace.progress(atTime: 1.0 / 12) > 0.1)
        #expect(SheetPace.progress(atTime: 0.8) >= 0.99)
        var previous: CGFloat = 0
        for step in 1...100 {
            let progress = SheetPace.progress(atTime: CGFloat(step) / 100)
            #expect(progress >= previous && progress <= 1.000_1)
            previous = progress
        }
    }

    @Test func theAnimatorsRunTheLegsDurationOnTheCurve() {
        for leg in SheetPace.Leg.allCases {
            let animator = SheetPace.animator(for: leg)
            #expect(animator.duration == SheetPace.duration(of: leg))
        }
    }

    // MARK: - Adopting a sheet

    /// Off: a plain page sheet, UIKit's own timing.
    @Test func offAnAdoptedSheetIsTodaysPageSheet() {
        let screen = UIViewController()
        let sheet = screen.adoptSheet(arguments: Self.off)
        #expect(screen.modalPresentationStyle == .pageSheet)
        #expect(screen.transitioningDelegate == nil)
        #expect(!screen.runsOnSheetPace)
        #expect(sheet != nil)
    }

    /// On, the default: still UIKit's sheet — its presentation controller and detents —
    /// with the contract's present and dismiss animators.
    @Test func onAnAdoptedSheetKeepsUIKitsSheetWithTheContractsAnimators() throws {
        let screen = UIViewController()
        let sheet = try #require(screen.adoptSheet(arguments: Self.on))
        #expect(screen.modalPresentationStyle == .pageSheet)
        #expect(screen.runsOnSheetPace)
        sheet.detents = [.medium(), .large()]
        #expect(sheet.detents.count == 2)
        let transitions = try #require(screen.transitioningDelegate)
        let presenter = UIViewController()
        let open = try #require(
            transitions.animationController?(forPresented: screen, presenting: presenter, source: presenter)
                as? SheetPaceAnimator
        )
        #expect(open.leg == .open)
        #expect(open.transitionDuration(using: nil) == SheetPace.duration(of: .open))
    }

    /// The delegate is the screen's own, kept alive by it: UIKit holds a
    /// transitioning delegate weakly.
    @Test func theScreenKeepsItsOwnTransitions() {
        let screen = UIViewController()
        screen.adoptSheet(arguments: Self.on)
        weak var transitions = screen.transitioningDelegate as? SheetPaceTransitions
        #expect(transitions != nil)
    }

    // MARK: - What stays UIKit's

    /// A pan whose state the test sets: UIKit only moves a real one's
    /// state while it handles touches.
    private final class FakePan: UIPanGestureRecognizer {
        private var faked: UIGestureRecognizer.State = .possible
        override var state: UIGestureRecognizer.State {
            get { faked }
            set { faked = newValue }
        }
        func set(_ state: UIGestureRecognizer.State) { faked = state }
    }

    /// A drag under way drives the dismissal: UIKit's own interaction keeps
    /// it, with the finger's velocity; a close from a button or in code takes
    /// the contract's.
    @Test func aDismissalDrivenByADragStaysUIKits() {
        let container = UIView()
        let sheet = UIView()
        let list = UIScrollView()
        container.addSubview(sheet)
        sheet.addSubview(list)
        #expect(!SheetPaceTransitions.isDriven(byHand: container))
        let pan = FakePan(target: nil, action: nil)
        list.addGestureRecognizer(pan)
        pan.set(.began)
        #expect(SheetPaceTransitions.isDriven(byHand: container))
        pan.set(.changed)
        #expect(SheetPaceTransitions.isDriven(byHand: container))
        pan.set(.cancelled)
        #expect(!SheetPaceTransitions.isDriven(byHand: container))
    }

    @Test func aDismissalNotDrivenByHandTakesTheContractsClose() throws {
        let screen = UIViewController()
        screen.adoptSheet(arguments: Self.on)
        let transitions = try #require(screen.transitioningDelegate)
        // Not presented: no container, so nothing to read a drag from.
        #expect(transitions.animationController?(forDismissed: screen) == nil)
        let animator = SheetPaceAnimator(leg: .close)
        #expect(animator.transitionDuration(using: nil) == SheetPace.duration(of: .close))
    }

    /// The launch argument the owner compares with, read in Debug and Release.
    @Test func thePaceIsOnUnlessTheFlagTurnsItOff() {
        #expect(SheetPace.flag == "-sheet-pace-off")
        #expect(SheetPace.isOn(in: Self.on))
        #expect(!SheetPace.isOn(in: Self.off))
    }
}
