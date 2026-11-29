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
}
