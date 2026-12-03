import Testing
import UIKit
@testable import DesignSystem

/// #2577: in a real navigation bar, `[bell][selector] ——— [✎]`, the gap the
/// bar DRAWS between the bell's platter and the selector's equals the one
/// between the selector's and the trailing item's, to within a point — the
/// budget an estimate, the balance measured on what UIKit laid out.
@MainActor
struct BarSelectorBalanceTests {
    private final class Screen: UIViewController {}

    @Test(arguments: [CGSize(width: 402, height: 874), CGSize(width: 375, height: 667)])
    func theDrawnGapsAreEqualOnEachSideOfTheSelector(size: CGSize) async throws {
        let strip = PagedTabBar(titles: ["Chats", "Requests", "Suggestions"], style: .navigationTitle)
        strip.setBadge(44, at: 0)
        strip.setBadge(8, at: 1)
        let selector = BarSelectorItem(strip: strip, id: "test.selector")
        let bell = BarItems.icon(id: "test.bell", image: UIImage(systemName: "bell"), label: "Bell", action: {})
        bell.sharesBackground = false
        let compose = BarItems.icon(
            id: "test.compose", image: UIImage(systemName: "square.and.pencil"), label: "Compose", action: {}
        )
        let screen = Screen()
        let navigation = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = navigation
        window.isHidden = false
        defer { window.isHidden = true }
        let bar = navigation.navigationBar
        let budget = BarSelectorBudget(
            barWidth: size.width,
            leadingWidths: [BarSelectorBudget.width(of: bell)],
            trailingWidths: [BarSelectorBudget.width(of: compose)]
        )
        selector.fit(budget)
        screen.navigationItem.rightBarButtonItems = [compose]
        screen.navigationItem.leftBarButtonItems = selector.leadingGroup(after: bell)
        window.layoutIfNeeded()

        // The bar hosts its items over a few turns; each balance is laid out
        // again before the next is measured.
        let label = "\(Int(size.width))pt"
        for _ in 0..<100 where selector.drawnGaps(in: bar) == nil {
            try await Task.sleep(for: .milliseconds(50))
            bar.layoutIfNeeded()
        }
        let first = try #require(selector.drawnGaps(in: bar), "\(label): the selector or a neighbour is not in the bar")
        for _ in 0..<6 where selector.balanceGaps(in: bar, budget: budget) {
            bar.setNeedsLayout()
            bar.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            bar.layoutIfNeeded()
        }

        #expect(selector.isHosted, "\(label): the balance swept the selector into a •••")
        let gaps = try #require(selector.drawnGaps(in: bar), "\(label): a neighbour left the bar")
        if budget.balancesGaps {
            #expect(abs(gaps.leading - gaps.trailing) <= 1,
                    "\(label): bell → selector \(gaps.leading), selector → compose \(gaps.trailing)")
            // A sweep a widening balance tipped steps back a point, and the
            // balance never widens past it again (UIKit: 12 drew, 11 swept).
            if selector.balance > 0 {
                let balanced = strip.intrinsicContentSize.width
                #expect(selector.narrowAfterOverflow(budget))
                #expect(abs(strip.intrinsicContentSize.width - (balanced - 1)) < 0.5, "\(label)")
                #expect(selector.trim == 0, "\(label): a trim where a point was enough")
                #expect(!selector.balanceGaps(in: bar, budget: budget), "\(label): widened past the sweep")
                #expect(abs(strip.intrinsicContentSize.width - (balanced - 1)) < 0.5, "\(label)")
            }
        } else {
            // iOS 26: the bar keeps its own gap before the trailing group, and
            // the selector is not balanced against it.
            #expect(selector.balance == 0 && gaps.trailing >= first.trailing - 0.5, "\(label): \(gaps)")
        }
    }

    /// #2601: `[bell][selector]` with NOTHING after it — the selector's start
    /// corrected on what the bar drew (the bell charged 49pt, drawn 44 on the
    /// iOS 27.2 simulator), so its platter ends `trailingGap` past the bar's
    /// margin, the group still in the bar; a sweep drops the correction for
    /// good. On iOS 26 (not probed) nothing is corrected.
    @Test(arguments: [CGSize(width: 402, height: 874), CGSize(width: 375, height: 667)])
    func withNothingTrailingThePlatterEndsWhereTheBudgetPutsIt(size: CGSize) async throws {
        let strip = PagedTabBar(titles: ["Posts", "Channels", "History"], style: .navigationTitle)
        let selector = BarSelectorItem(strip: strip, id: "test.selector")
        let bell = BarItems.icon(id: "test.bell", image: UIImage(systemName: "bell"), label: "Bell", action: {})
        bell.sharesBackground = false
        let screen = Screen()
        let navigation = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = navigation
        window.isHidden = false
        defer { window.isHidden = true }
        let bar = navigation.navigationBar
        let budget = BarSelectorBudget(barWidth: size.width, leadingWidths: [BarSelectorBudget.width(of: bell)])
        selector.fit(budget)
        screen.navigationItem.leftBarButtonItems = selector.leadingGroup(after: bell)
        window.layoutIfNeeded()

        let label = "\(Int(size.width))pt"
        func platters() -> (selector: CGRect, lead: CGRect?, trail: CGRect?) {
            BarSelectorGaps.platters(around: strip, in: bar)
        }
        for _ in 0..<100 where !(selector.isHosted && platters().lead != nil) {
            try await Task.sleep(for: .milliseconds(50))
            bar.layoutIfNeeded()
        }
        try #require(selector.isHosted && platters().lead != nil,
                     "\(label): the selector or the bell is not in the bar")
        guard budget.correctsLead else {
            #expect(!selector.correctLead(in: bar, budget: budget), "\(label): corrected where nothing was probed")
            return
        }
        for _ in 0..<4 where selector.correctLead(in: bar, budget: budget) {
            bar.setNeedsLayout()
            bar.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            bar.layoutIfNeeded()
        }

        #expect(selector.isHosted && !BarSelectorItem.showsOverflow(in: bar),
                "\(label): the correction swept the group")
        let end = size.width - platters().selector.maxX
        let wanted = BarSelectorBudget.margin(forBarWidth: size.width) + budget.trailingGap
        #expect(abs(end - wanted) <= 1, "\(label): the platter ends \(end)pt from the edge, \(wanted) wanted")
        #expect(selector.leadCorrection == (budget.selectorStart - platters().selector.minX).rounded(.down),
                "\(label): the miss at the start, \(selector.leadCorrection)")

        // A sweep drops the correction, and it never widens again here.
        if selector.leadCorrection > 0 {
            #expect(selector.narrowAfterOverflow(budget))
            #expect(selector.leadCorrection == 0 && selector.trim == 0, "\(label): a trim where dropping was enough")
            screen.navigationItem.leftBarButtonItems = selector.leadingGroup(after: bell)
            bar.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            bar.layoutIfNeeded()
            #expect(!selector.correctLead(in: bar, budget: budget), "\(label): widened past the sweep")
        }
    }

    /// #2601: the bell's platter read BEFORE the strip goes in after it
    /// (`primeLead`, the own profile crossing its threshold) — the strip
    /// enters at its final width, and the bar's drawing leaves nothing to
    /// correct.
    @Test(arguments: [CGSize(width: 402, height: 874), CGSize(width: 375, height: 667)])
    func aPrimedStripEntersAtItsFinalWidth(size: CGSize) async throws {
        let strip = PagedTabBar(titles: ["Posts", "Channels", "History"], style: .navigationTitle)
        let selector = BarSelectorItem(strip: strip, id: "test.selector")
        let bell = BarItems.icon(id: "test.bell", image: UIImage(systemName: "bell"), label: "Bell", action: {})
        bell.sharesBackground = false
        let screen = Screen()
        let navigation = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = navigation
        window.isHidden = false
        defer { window.isHidden = true }
        let bar = navigation.navigationBar
        let budget = BarSelectorBudget(barWidth: size.width, leadingWidths: [BarSelectorBudget.width(of: bell)])
        let label = "\(Int(size.width))pt"

        // At rest: the bell alone.
        screen.navigationItem.leftBarButtonItems = [bell]
        window.layoutIfNeeded()
        for _ in 0..<100 where BarSelectorGaps.leadingEnd(in: bar, items: 1) == nil {
            try await Task.sleep(for: .milliseconds(50))
            bar.layoutIfNeeded()
        }
        let bellEnd = try #require(BarSelectorGaps.leadingEnd(in: bar, items: 1), "\(label): the bell is not drawn")
        selector.primeLead(in: bar, budget: budget)
        guard budget.correctsLead else {
            #expect(selector.leadCorrection == 0, "\(label): primed where nothing was probed")
            return
        }
        let miss = (budget.selectorStart - bellEnd - BarSelectorBudget.leadingGap).rounded(.down)
        #expect(selector.leadCorrection == miss, "\(label): primed \(selector.leadCorrection), the bell missed \(miss)")

        // Past the threshold: the strip goes in, fitted with the primed miss.
        selector.fit(budget)
        screen.navigationItem.leftBarButtonItems = selector.leadingGroup(after: bell)
        bar.layoutIfNeeded()
        for _ in 0..<100 where !selector.isHosted {
            try await Task.sleep(for: .milliseconds(50))
            bar.layoutIfNeeded()
        }
        #expect(selector.isHosted && !BarSelectorItem.showsOverflow(in: bar), "\(label): the group was swept")
        #expect(!selector.correctLead(in: bar, budget: budget), "\(label): the drawn bar still had a miss to correct")
        let end = size.width - BarSelectorGaps.platters(around: strip, in: bar).selector.maxX
        let wanted = BarSelectorBudget.margin(forBarWidth: size.width) + budget.trailingGap
        #expect(abs(end - wanted) <= 1, "\(label): the platter ends \(end)pt from the edge, \(wanted) wanted")
    }

    /// The owner's device, 2026-12-03: back from a conversation, the inbox's
    /// items grew into place after the pop, and the loop measured platters
    /// still growing, "balanced" gaps that were only in motion and widened
    /// the selector until the bar swept the whole group into a `•••`. While
    /// the strip is drawn scaled, or the stack moves, a round measures
    /// nothing and changes nothing; the bar at rest is measured. And a fresh
    /// loop supersedes the one before it.
    @Test func theLoopWaitsWhileTheItemsMoveAndAFreshOneSupersedesIt() async throws {
        let strip = PagedTabBar(titles: ["Chats", "Requests", "Suggestions"], style: .navigationTitle)
        strip.setBadge(44, at: 0)
        let selector = BarSelectorItem(strip: strip, id: "test.selector")
        let bell = BarItems.icon(id: "test.bell", image: UIImage(systemName: "bell"), label: "Bell", action: {})
        bell.sharesBackground = false
        let compose = BarItems.icon(
            id: "test.compose", image: UIImage(systemName: "square.and.pencil"), label: "Compose", action: {}
        )
        let screen = Screen()
        let navigation = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.rootViewController = navigation
        window.isHidden = false
        defer { window.isHidden = true }
        let bar = navigation.navigationBar
        let budget = BarSelectorBudget(
            barWidth: 440,
            leadingWidths: [BarSelectorBudget.width(of: bell)],
            trailingWidths: [BarSelectorBudget.width(of: compose)]
        )
        selector.fit(budget)
        screen.navigationItem.rightBarButtonItems = [compose]
        screen.navigationItem.leftBarButtonItems = selector.leadingGroup(after: bell)
        window.layoutIfNeeded()
        for _ in 0..<100 where !selector.isHosted {
            try await Task.sleep(for: .milliseconds(50))
            bar.layoutIfNeeded()
        }
        try #require(selector.isHosted, "the bar never hosted the strip")
        let stated = strip.intrinsicContentSize.width

        var moving = true
        var log: [[String]] = [[], [], []]
        func start(_ index: Int) {
            selector.settle(
                in: bar,
                budget: { budget },
                isLive: { true },
                rewriteLeading: {},
                rewriteTrailing: {},
                inTransition: { moving },
                trace: { log[index].append($0) }
            )
        }
        func expectOnlyWaits(_ index: Int, _ why: String) {
            #expect(!log[index].isEmpty && log[index].allSatisfy { $0.hasPrefix("wait") }, "\(why): \(log[index])")
            #expect(selector.balance == 0 && selector.trim == 0, "\(why): a round acted")
            #expect(abs(strip.intrinsicContentSize.width - stated) < 0.5, "\(why): the width moved")
        }

        // The stack moves.
        start(0)
        try await Task.sleep(for: .milliseconds(350))
        expectOnlyWaits(0, "while the stack moved")

        // The stack is still, the items still grow into place; a fresh loop
        // (the screen's appearance) takes over and the first stops.
        strip.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        moving = false
        start(1)
        try await Task.sleep(for: .milliseconds(350))
        #expect(Self.isScaled(strip, in: bar))
        expectOnlyWaits(1, "while the strip grew")

        // The strip at rest, the bell still growing: the bar is not at rest.
        strip.transform = .identity
        let bellButton = try #require(Self.firstControl(in: bar, leftOf: strip), "no bell drawn")
        bellButton.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        start(1)
        try await Task.sleep(for: .milliseconds(350))
        expectOnlyWaits(1, "while the bell grew")

        // At rest: measured.
        bellButton.transform = .identity
        start(2)
        for _ in 0..<40 where !log[2].contains(where: { $0.hasPrefix("check") }) {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(log[2].contains { $0.hasPrefix("check") }, "the bar at rest was never measured: \(log[2])")
        #expect(!log[0].contains { $0.hasPrefix("check") } && !log[1].contains { $0.hasPrefix("check") },
                "a superseded loop measured too: \(log[0]) \(log[1])")
    }

    /// The owner's device, 2026-12-03: 12.14 / 12.05pt read as a −1pt
    /// balance, and the strip's titles jumped 2.7pt once the bar was at rest.
    /// Gaps within a point are equal; past that, whole points, down.
    @Test func gapsWithinAPointAreEqual() {
        #expect(BarSelectorItem.balanceStep(leading: 12.14, trailing: 12.05) == 0)
        #expect(BarSelectorItem.balanceStep(leading: 12, trailing: 12.9) == 0)
        #expect(BarSelectorItem.balanceStep(leading: 12.5, trailing: 11.6) == 0)
        #expect(BarSelectorItem.balanceStep(leading: 12, trailing: 13) == 1)
        #expect(BarSelectorItem.balanceStep(leading: 12, trailing: 20) == 8)
        #expect(BarSelectorItem.balanceStep(leading: 12, trailing: 14.7) == 2)
        #expect(BarSelectorItem.balanceStep(leading: 13.5, trailing: 12) == -2)
    }

    private static func isScaled(_ view: UIView, in bar: UIView) -> Bool {
        BarSelectorItem.isDrawnScaled(view, in: bar)
    }

    /// The outermost control drawn left of `strip` on its row: the bell.
    private static func firstControl(in bar: UIView, leftOf strip: UIView) -> UIView? {
        let selector = strip.convert(strip.bounds, to: bar)
        func walk(_ view: UIView) -> UIView? {
            guard view.window != nil, !view.isHidden, view !== strip else { return nil }
            if view is UIControl, !strip.isDescendant(of: view) {
                let frame = view.convert(view.bounds, to: bar)
                if frame.maxX <= selector.minX, frame.minY < selector.midY, frame.maxY > selector.midY { return view }
            }
            for sub in view.subviews { if let found = walk(sub) { return found } }
            return nil
        }
        return walk(bar)
    }
}
