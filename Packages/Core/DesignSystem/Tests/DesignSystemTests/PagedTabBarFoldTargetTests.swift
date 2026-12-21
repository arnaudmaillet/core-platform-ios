import Testing
import UIKit
@testable import DesignSystem

/// #3007 (the owner's 60 fps recording, 2026-12-17): on a tab change the
/// profile's pill landed ~13 pt off the chosen tab, held, then slid back.
/// The titles fold and unfold with the selection (#2953), so the segments'
/// widths change with it, and the lens was read from the frames the row had
/// BEFORE it laid out the new widths: the pill's first target was where
/// Channels stood while Posts still had its title. The target is now the
/// chosen tab's rect in the layout that will be shown, from the first move.
@MainActor
struct PagedTabBarFoldTargetTests {
    private static let tabs = [
        SelectorTab(title: "Posts", symbol: .postsGrid),
        SelectorTab(title: "Channels", symbol: .megaphone),
        SelectorTab(title: "History", symbol: .activity),
    ]

    enum Host: String, CaseIterable, CustomTestStringConvertible {
        /// A strip filling its ceiling, as the bar's item dresses it.
        case strip
        /// The profile's: a `BarSelectorItem` in a navigation bar's leading group.
        case navigationBar
        var testDescription: String { rawValue }
    }

    /// A tab change, from one index to another.
    struct Change: Sendable, CustomTestStringConvertible {
        let from: Int, to: Int
        var testDescription: String { "\(from)→\(to)" }
    }

    nonisolated private static let changes = [Change(from: 0, to: 1), Change(from: 1, to: 0), Change(from: 1, to: 2), Change(from: 2, to: 0)]

    /// The strip on a window, laid out, the pill free to move on the test's clock.
    private static func stage(_ host: Host) -> (UIWindow, PagedTabBar) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let strip = PagedTabBar(titles: [], style: .navigationTitle)
        strip.setTabs(tabs)
        let screen = UIViewController()
        switch host {
        case .strip:
            window.rootViewController = screen
            strip.fillsCeiling = true
            strip.widthCeiling = 300
            strip.frame = CGRect(x: 60, y: 60, width: 300, height: strip.intrinsicContentSize.height)
            screen.view.addSubview(strip)
        case .navigationBar:
            let item = BarSelectorItem(strip: strip, id: "test.selector")
            item.fit(BarSelectorBudget(barWidth: 440, leadingWidths: [BarSelectorBudget.platter]))
            screen.navigationItem.leftBarButtonItems = item.leadingGroup(after: nil)
            window.rootViewController = UINavigationController(rootViewController: screen)
        }
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        strip.debugLetPillMove(true)
        strip.debugEndPillLayout()
        return (window, strip)
    }

    /// A tap that folds Posts' title and unfolds Channels': the lens's FIRST
    /// target — before any later layout pass — is its rest, and the pill
    /// goes there in one move: no stop, no way back.
    @Test(arguments: Host.allCases, changes)
    func aTapsFirstTargetIsTheRestFrame(host: Host, change: Change) {
        let (window, strip) = Self.stage(host)
        defer { window.isHidden = true }
        if change.from != 0 {
            strip.select(change.from)
            window.layoutIfNeeded()
            strip.debugRunPillToRest()
        }
        strip.debugSimulateTap(at: change.to)
        let first = strip.debugPillInViewport
        var drawn: [CGFloat] = []
        for _ in 0..<120 {
            window.layoutIfNeeded()
            strip.debugAdvancePill(frames: 2)
            drawn.append(strip.debugPillBodyFrame.midX)
        }
        window.layoutIfNeeded()
        strip.debugRunPillToRest()
        let rest = strip.debugPillInViewport
        let tag = "\(host) \(change.from)→\(change.to)"
        #expect(abs(first.midX - rest.midX) < 0.5 && abs(first.width - rest.width) < 0.5,
                "\(tag): the first target \(first) is not the rest \(rest)")
        let way = (drawn.last ?? 0) - (drawn.first ?? 0)
        let backwards = zip(drawn, drawn.dropFirst()).map { ($1 - $0) * (way < 0 ? -1 : 1) }.filter { $0 < -0.5 }
        #expect(backwards.isEmpty, "\(tag): the pill turned back on its way: \(backwards)")
        #expect(abs(strip.debugPillBodyFrame.midX - strip.debugPillInViewport.offsetBy(dx: strip.debugStripOffset, dy: 0).midX) < 0.5)
    }

    /// History brings Select into the bar, which narrows the strip in the
    /// tap's own turn (`ProfileTabPages.adoptTab`): the pill still FLIES —
    /// the resize does not land it at once — and its first target is the
    /// tab's rest in the narrower strip, so it moves once and never runs to
    /// the old strip's end.
    @Test func aStripNarrowedInTheTapsTurnKeepsTheFlightAndItsTarget() {
        let (window, strip) = Self.stage(.strip)
        defer { window.isHidden = true }
        let start = strip.debugPillBodyFrame.midX
        strip.debugSimulateTap(at: 2)
        strip.widthCeiling = 250
        strip.frame.size.width = 250
        window.layoutIfNeeded()
        let first = strip.debugPillInViewport
        #expect(strip.debugPillIsMoving && abs(strip.debugPillBodyFrame.midX - start) < 0.5,
                "the resize landed the pill at once: \(strip.debugPillBodyFrame) from \(start)")
        var drawn: [CGFloat] = []
        for _ in 0..<120 {
            window.layoutIfNeeded()
            strip.debugAdvancePill(frames: 2)
            drawn.append(strip.debugPillBodyFrame.midX)
        }
        strip.debugRunPillToRest()
        let rest = strip.debugPillInViewport
        #expect(abs(first.midX - rest.midX) < 0.5, "the first target \(first) is not the rest \(rest)")
        #expect(zip(drawn, drawn.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }, "the pill turned back: \(drawn)")
        #expect(rest.maxX <= 250 + 0.5, "the pill runs past the narrower strip's end: \(rest)")
    }

    /// The pages swiped, frame by frame: at every step the lens stands where
    /// the layout of that step puts it — never a pass behind.
    @Test(arguments: Host.allCases)
    func aSwipesModelIsNeverAPassBehind(host: Host) {
        let (window, strip) = Self.stage(host)
        defer { window.isHidden = true }
        for step in 1...20 {
            strip.setProgress(CGFloat(step) / 10)
            let read = strip.debugPillInViewport
            window.layoutIfNeeded()
            let laidOut = strip.debugPillInViewport
            #expect(abs(read.midX - laidOut.midX) < 0.5 && abs(read.width - laidOut.width) < 0.5,
                    "\(host) at \(CGFloat(step) / 10): \(read) before the pass, \(laidOut) after")
        }
    }
}
