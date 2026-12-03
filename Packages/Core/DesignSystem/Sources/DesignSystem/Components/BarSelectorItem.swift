import UIKit

/// A `PagedTabBar` in the NAVIGATION BAR's leading group, right after the
/// bell — the paged tab roots' one rule (#2337, the owner 2026-11-12): For
/// You's `[bell][Feed | Shots]` since 2026-10-25, Messages'
/// `[bell][Chats | Requests | Suggestions]` since #2337.
///
/// The navigation-bar sibling of `SelectorToolbarItem` (a pushed screen's
/// bottom toolbar) and `SelectorAccessory` (the profile's band). The recipe is
/// For You's — `.navigationTitle`, `.platter` (the bar item's glass draws the
/// capsule), `BarItems.container` under a stable identifier, its own platter
/// after the bell (`BarItems.separator()`) — plus the WIDTH RULE a strip with
/// three counted titles needs and two short ones never did:
///
/// - **The bar never collapses into a `•••`** (R4). The selector is the last
///   priority: it takes what the other items leave (`BarSelectorBudget`),
///   scrolls past that (`PagedTabBar.widthCeiling`), and never asks for less
///   than one bubble (the rule since 2026-08-19).
/// - **15pt if it fits, otherwise 13pt** (`PagedTabBar.TitleSize`), the size
///   the inbox's titles wore in the bar in August.
/// - **All the room the bar leaves** (#2601, the owner 2026-11-29): the
///   platter runs to the budget's ceiling whatever its titles need, and the
///   titles fill it — equal slots when they fit, otherwise their own widths
///   sharing the slack (`PagedTabBar.fillsCeiling`). Selectors anywhere else
///   keep hugging their titles.
/// - **The same gap on both sides** (#2577, the owner 2026-11-26): bell →
///   selector = selector → trailing item, measured on the drawn platters
///   (`balanceGaps(in:budget:)`).
///
/// ⚠️ **ONE ITEM FOR THE STRIP'S LIFE, AS FOR YOU'S.** A width change (a
/// count, the title size) is told IN PLACE: the strip re-states its
/// intrinsic size and `fit(_:)` answers that it moved, so the host asks its
/// bar to lay out again. The strip's frame is never written: the bar sizes it
/// from its intrinsic size. The one re-mint is after a sweep into a `•••`
/// (`narrowAfterOverflow`): a swept group is measured again only for a new
/// item.
///
/// ⚠️ **AND THE CEILING IS APPLIED BEFORE THE BAR FIRST MEASURES IT.** The
/// host fits the strip as it composes its bar, before the screen is ever on
/// show: measured on 2026-08-19, a cap applied only once the view was hosted
/// was applied to nothing, and the whole toolbar went into a `•••` on an
/// iPhone SE (`navbar-leading-selector-collapse`).
@MainActor
public final class BarSelectorItem {
    /// The strip, as the host built it (titles, badges, its actions).
    public let strip: PagedTabBar
    /// The item's identifier, stable across launches.
    public let id: String
    /// The item the host puts after the bell — the same one for the strip's
    /// life (see the type's note), except after a sweep into a `•••`
    /// (`narrowAfterOverflow`), when only a fresh item makes the bar measure
    /// again.
    public private(set) var item: UIBarButtonItem
    /// Points taken off the budget's ceiling after the bar swept the group.
    public private(set) var trim: CGFloat = 0
    /// How much each sweep takes off: fine, so a trailing item a few
    /// points short of room (Select on the profile's bar, 81pt drawn in
    /// 80) costs the strip 8pt, not 24, and the gap after it stays close
    /// to the gap before it (#2475). `settle` allows enough rounds for the
    /// largest text sizes.
    public static let trimStep: CGFloat = 8
    /// What keeps the bell and the strip two platters rather than one shared
    /// pill — one instance, so an identical group compares identical.
    private let separator = BarItems.separator()
    /// The width the strip last stated; nil before the first fit.
    private var statedWidth: CGFloat?
    /// The title budget the host last fitted with, kept for the narrowing a
    /// sweep asks for.
    private var lastTitleBudget: BarSelectorBudget?
    /// Points the last balance added to the ceiling (#2577) — what the
    /// budget's estimates missed, as the bar drew it — and the budget it was
    /// measured under. It holds while the budget stays close to that one
    /// (`BarSelectorBudget.isClose(to:)`: the bell's glyph swapped for its
    /// badged one is a point wider); a new bar width or text size drops it.
    public private(set) var balance: CGFloat = 0
    private var balancedBudget: BarSelectorBudget?
    /// Below the width a balance tipped into a sweep, under that budget.
    private var balancedWidthCap = CGFloat.greatestFiniteMagnitude
    #if DEBUG
    /// Points the edge probe adds to the ceiling (`debugProbeEdge`, #2601).
    var debugProbeExtra: CGFloat = 0
    #endif
    /// False once a trim narrowed the strip: a balance then only narrows.
    private var balanceMayWiden = true
    /// Points the bar's DRAWN start of the selector moved its ceiling by,
    /// with nothing trailing (#2601, `correctLead`): what the leading items'
    /// estimates missed — the bell charged 49pt, drawn 44 on the iOS 27.2
    /// simulator. Held for the bar width and leading items it was measured
    /// under (`leadBudget`), whatever the page.
    public private(set) var leadCorrection: CGFloat = 0
    private var leadBudget: BarSelectorBudget?
    /// False once a correction tipped into a sweep under `leadBudget`.
    private var leadMayWiden = true
    /// The loop `settle` runs now: a fresh `settle` supersedes the one before
    /// it, so two loops never answer the same gap twice.
    private var settleGeneration = 0

    public init(strip: PagedTabBar, id: String) {
        Self.dressForBar(strip)
        self.strip = strip
        self.id = id
        item = BarItems.container(id: id, view: strip)
    }

    /// The strip as a bar item holds it: the platter is the bar's glass and
    /// it takes its ceiling, the room the bar leaves.
    ///
    /// ⚠️ **TO THE CEILING, AND THE TITLES FILL IT** (#2601, the owner
    /// 2026-11-29, on device: "the selectors in a top toolbar should take all
    /// the width available, not their elements' intrinsic width"). This
    /// reverses #2589's hug (2026-11-28: the platter as wide as its titles,
    /// the slack after it) back to #2577's platter running to the room — and
    /// the segments now share that room (`PagedTabBar.fillsCeiling`) instead
    /// of sitting centred with dead glass at both ends. The header's strip
    /// (`HeroSelectorSlot`) and every other host keep their rule.
    private static func dressForBar(_ strip: PagedTabBar) {
        strip.hosting = .platter
        strip.fillsWidth = false
        strip.fillsCeiling = true
        // The bar sizes a custom view from its intrinsic size, as the inbox's.
        strip.translatesAutoresizingMaskIntoConstraints = true
    }

    /// The strip comes (back) into the bar from another home — the
    /// profile's header (#2475), which hosts the same strip at rest.
    ///
    /// ⚠️ **A FRESH ITEM, UNDER THE SAME IDENTIFIER.** An item that left its
    /// group comes back new (`BarItemStore`), and here for a reason of its
    /// own: UIKit keeps a custom view's wrapper with its item, and the strip
    /// was taken out of that wrapper while it lived elsewhere. The strip is
    /// dressed for the bar again and fitted afresh by the host's next `fit`.
    /// The host writes its leading group with the new `item`.
    public func enterBar() {
        strip.removeFromSuperview()
        Self.dressForBar(strip)
        statedWidth = nil
        item = BarItems.container(id: id, view: strip)
    }

    /// The leading group: `[lead][selector]` — the bell, then the strip in a
    /// platter of its own — or the strip alone with nothing to lead it.
    public func leadingGroup(after lead: UIBarButtonItem?) -> [UIBarButtonItem] {
        guard let lead else { return [item] }
        return [lead, separator, item]
    }

    /// Fits the strip to the room `budget` leaves: the title size and the
    /// ceiling. Returns true when the width the strip states moved, so the
    /// host lays its bar out again — the item stays the same.
    ///
    /// `titleBudget`, when given, decides the title size instead of `budget`
    /// (#2411): an item that comes into the bar without taking the titles'
    /// size — the inbox's compose item — narrows the strip, which scrolls,
    /// and no title shrinks for it.
    @discardableResult
    public func fit(_ budget: BarSelectorBudget, titleBudget: BarSelectorBudget? = nil) -> Bool {
        if let balancedBudget, !balancedBudget.isClose(to: budget) {
            self.balancedBudget = nil
            balance = 0
            balancedWidthCap = .greatestFiniteMagnitude
        }
        let ceiling = ceiling(for: budget)
        lastTitleBudget = titleBudget
        let titleRoom = titleBudget.map(self.ceiling(for:)) ?? ceiling
        strip.titleSize = strip.preferredWidth(at: .regular) <= titleRoom + 0.5 ? .regular : .compact
        strip.widthCeiling = ceiling
        let width = strip.intrinsicContentSize.width
        layOutOffScreen()
        if let statedWidth, abs(statedWidth - width) <= 0.5 { return false }
        statedWidth = width
        return true
    }

    /// A strip on no screen — on its way into the bar, from the header or
    /// new — laid out at once at the width it states, without animation.
    ///
    /// ⚠️ **OR THE BAR'S MORPH ANIMATES THE ROW FROM ITS OLD HOME** (#2601,
    /// the owner's device): the strip came from the header with the
    /// header's layout — its row, its segments and its pill laid across the
    /// header's width — and its first layout at the bar's width ran inside
    /// the bar's item animation, so once the platter had landed the titles
    /// and the pill slid on by 10–13pt. Laid out here, the bar's first pass
    /// finds every frame where it belongs and moves nothing inside the
    /// strip. On screen, the bar owns the frame.
    private func layOutOffScreen() {
        guard strip.window == nil else { return }
        let size = strip.intrinsicContentSize
        UIView.performWithoutAnimation {
            strip.bounds.size = size
            strip.setNeedsLayout()
            strip.layoutIfNeeded()
        }
    }

    /// The strip view's ceiling under `budget`, plus the balance measured
    /// under it, less any trim — never below one bubble.
    public func ceiling(for budget: BarSelectorBudget) -> CGFloat {
        let bubble = strip.intrinsicContentSize.height
        var ceiling = budget.selectorCeiling(bubble: bubble, ring: strip.hosting.overhang)
        #if DEBUG
        ceiling += debugProbeExtra
        #endif
        if budget.correctsLead, leadBudget?.isClose(to: budget) == true { ceiling += leadCorrection }
        guard balancedBudget?.isClose(to: budget) == true else { return max(bubble, ceiling - trim) }
        return max(bubble, min(ceiling + balance, balancedWidthCap) - trim)
    }

    /// Makes the two gaps the bar DREW equal (#2577): bell → selector and
    /// selector → trailing item, on the platters, once the bar has laid the
    /// strip out. The budget is an estimate — a glyph's bubble is 44pt on the
    /// iOS 27.2 simulator and was 48 on 27.0 (`BarSelectorBudget`) — so the
    /// difference is measured and the ceiling moved by it. Returns true when
    /// the stated width moved: the host lays its bar out again.
    ///
    /// Only where UIKit lets the selector run to the leading spacing before
    /// the trailing group (`BarSelectorBudget.balancesGaps`): on iOS 26 the
    /// bar keeps 24pt there, and a balance would sweep the group into a
    /// `•••`. Never widens past a width that swept (`narrowAfterOverflow`).
    @discardableResult
    public func balanceGaps(in bar: UIView, budget: BarSelectorBudget) -> Bool {
        guard budget.balancesGaps, let gaps = drawnGaps(in: bar) else { return false }
        var delta = Self.balanceStep(leading: gaps.leading, trailing: gaps.trailing)
        if !balanceMayWiden { delta = min(delta, 0) }
        guard delta != 0 else { return false }
        let previous = balance
        balance = (balancedBudget?.isClose(to: budget) == true ? balance : 0) + delta
        balancedBudget = budget
        guard fit(budget, titleBudget: lastTitleBudget) else {
            // Held at the cap: nothing moved, nothing to keep.
            balance = previous
            return false
        }
        return true
    }

    /// Moves the ceiling by what the bar's DRAWN start of the selector
    /// differs from the budget's (`selectorStart`), with nothing trailing
    /// (#2601): the leading items' estimates corrected, so the platter ends
    /// where the budget puts it — `trailingGap` past the margin. Returns true
    /// when the stated width moved: the host lays its bar out again.
    ///
    /// ⚠️ **THE START, NOT THE END, IS READ**: where the selector starts does
    /// not depend on its width, so one reading settles it even if the bar
    /// draws the platter a pass late (the profile's bar did, #2475: the gap
    /// balance read after each widening widened again until a sweep).
    ///
    /// Only where the budget says so (`correctsLead`: iOS 27, an item before,
    /// nothing after). Never widens again after a correction swept the group
    /// (`narrowAfterOverflow`).
    @discardableResult
    public func correctLead(in bar: UIView, budget: BarSelectorBudget) -> Bool {
        guard budget.correctsLead, isHosted, strip.isDescendant(of: bar) else { return false }
        let row = BarSelectorGaps.platters(around: strip, in: bar)
        guard row.lead != nil, row.trail == nil else { return false }
        if leadBudget?.isClose(to: budget) != true {
            leadBudget = budget
            leadCorrection = 0
            leadMayWiden = true
        }
        // The whole miss, not a step: the start does not move with the
        // width. Whole points, down: the end gap's floor is UIKit's, to the
        // point.
        var correction = (budget.selectorStart - row.selector.minX).rounded(.down)
        if !leadMayWiden { correction = min(correction, leadCorrection) }
        // ⚠️ A DEAD BAND, NOT A POINT (#2601, the iOS 27.2 simulator at
        // 440pt): the drawn start reads a fraction either side of a point
        // from one pass to the next, a primed 5 was re-read as 6, then 5,
        // and each width change in the bar re-ran UIKit's platter morph —
        // the strip flashed at its titles' width. `edgeSafety` covers a
        // point either way.
        guard abs(correction - leadCorrection) >= Self.leadDeadBand else { return false }
        let previous = leadCorrection
        leadCorrection = correction
        guard fit(budget, titleBudget: lastTitleBudget) else {
            leadCorrection = previous
            return false
        }
        return true
    }

    /// Primes `leadCorrection` from the leading items as `bar` draws them
    /// BEFORE the strip goes in (#2601): the bell is in the bar at rest, so
    /// its drawn platter says where the selector will start — its end and
    /// the leading spacing — and the strip enters at its final width, rather
    /// than widening a few points once the bar has drawn it
    /// (`correctLead`, which then finds nothing to move). Nothing changes
    /// unless the budget corrects (`correctsLead`), the strip is out of the
    /// bar, and the bar shows its leading items.
    public func primeLead(in bar: UIView, budget: BarSelectorBudget) {
        guard budget.correctsLead, !strip.isDescendant(of: bar),
              let end = BarSelectorGaps.leadingEnd(in: bar, items: budget.leadingWidths.count)
        else { return }
        if leadBudget?.isClose(to: budget) != true {
            leadBudget = budget
            leadCorrection = 0
            leadMayWiden = true
        }
        var correction = (budget.selectorStart - end - BarSelectorBudget.leadingGap).rounded(.down)
        if !leadMayWiden { correction = min(correction, leadCorrection) }
        leadCorrection = correction
    }

    /// What a balance moves the ceiling by for the two gaps the bar drew:
    /// whole points, down — a platter a third of a point past UIKit's minimum
    /// sweeps the group (12pt drew, 11 swept) — and nothing under a point.
    ///
    /// ⚠️ **GAPS WITHIN A POINT ARE EQUAL** (the owner's device, 2026-12-03):
    /// back from a conversation the bar drew 12.14 / 12.05pt, rounded down
    /// to a −1pt "balance". The narrower strip re-divided its slots, so its
    /// titles jumped 2.7pt once the bar had come to rest, and the selector
    /// read as recomputing itself.
    static func balanceStep(leading: CGFloat, trailing: CGFloat) -> CGFloat {
        let difference = trailing - leading
        guard abs(difference) >= 1 else { return 0 }
        return difference.rounded(.down)
    }

    /// The smallest move `correctLead` makes, in points.
    static let leadDeadBand: CGFloat = 2

    /// Whether the strip is on screen in its bar. A bar that swept the
    /// group into a `•••` hosts it nowhere: it has no window.
    public var isHosted: Bool { strip.window != nil }

    /// Once the bar has laid the group out (#2337, #2577): the same gap on
    /// both sides of the selector when nothing was swept — its start where
    /// the budget put it when nothing trails it (`correctLead`, #2601) — a
    /// narrower selector when something was swept; then again a moment
    /// later, until the bar settles. Bounded.
    ///
    /// ⚠️ **THE BAR'S ALLOWANCE IS UIKIT'S, NOT PUBLIC, AND A GROUP IT CANNOT
    /// FIT IS SWEPT WHOLE INTO A `•••`** — the bell with the selector, as the
    /// first cut of #2337 did on an iPhone 18 Pro (iOS 27.0) with the August
    /// budget. The budget is conservative; this is the net under it. A swept
    /// strip is in no window while the bar shows, so it is narrowed by a step
    /// and handed back as a fresh item (a swept group is measured again only
    /// for a new one), until it is hosted or down to one bubble.
    ///
    /// One loop for every bar selector — the inbox's (#2337) and the
    /// profile's (#2475). The host says whether its bar is still the one to
    /// settle (`isLive`: on show, on top, its bar shown), the budget it fits
    /// to now, and how to hand its groups back after a re-mint.
    /// `balances` false: only the overflow net, no equal-gap balance — the
    /// profile's bar, where the balance read its gaps wrong and widened the
    /// strip until the bar swept it (#2475, measured on the iOS 27.2
    /// simulator; see the composer's note).
    ///
    /// `trailing`: the trailing group's items, when the host can say — a
    /// custom view among them that has no window was swept, whatever
    /// UIKit's `•••` is called (`showsOverflow` reads "More", which the
    /// iOS 27.2 simulator's did not say: Select swept, nothing narrowed,
    /// #2475).
    ///
    /// ⚠️ **NOTHING IS MEASURED WHILE THE BAR'S ITEMS MOVE** (the owner's
    /// device, 2026-12-03). Back from a conversation, the inbox's items grow
    /// into place once the pop has ended: the bell drawn 35 → 43pt and the
    /// selector's platter 43 → 51pt over a few tenths of a second, measured
    /// on the iOS 27.2 iPhone 18 Pro Max simulator. Gaps read on platters
    /// still growing about their centres are not the bar's: each round
    /// "balanced" one (+1, +10, +8, +8pt) until the bar swept the bell, the
    /// selector and the compose item into a `•••`, and the net brought them
    /// back a moment later.
    ///
    /// The items do not grow together: the bell was drawn at 35pt while the
    /// strip was already at its own size, and that one round's +1pt was
    /// enough for UIKit to sweep the group (12pt drew, 11 swept).
    ///
    /// So a round waits while the strip or any control in the bar is drawn
    /// at another size than its own (`itemsAreGrowing`), and while the stack
    /// pushes, pops or presents (`inTransition`). It measures the bar at
    /// rest.
    public func settle(
        in bar: UINavigationBar,
        balances: Bool = true,
        trailing: @escaping @MainActor () -> [UIBarButtonItem] = { [] },
        budget: @escaping @MainActor () -> BarSelectorBudget,
        isLive: @escaping @MainActor () -> Bool,
        rewriteLeading: @escaping @MainActor () -> Void,
        rewriteTrailing: @escaping @MainActor () -> Void,
        inTransition: (@MainActor () -> Bool)? = nil,
        trace: @escaping @MainActor (String) -> Void = { _ in },
        attempt: Int = 0,
        generation: Int? = nil
    ) {
        if generation == nil { settleGeneration += 1 }
        let generation = generation ?? settleGeneration
        guard generation == settleGeneration, attempt < Self.settleRounds, isLive(), bar.window != nil,
              !bar.isHidden
        else { return }
        let inTransition = inTransition ?? { [weak bar] in bar.map(Self.isInTransition) ?? false }
        func nextRound() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak bar] in
                guard let self, let bar else { return }
                settle(
                    in: bar, balances: balances, trailing: trailing, budget: budget, isLive: isLive,
                    rewriteLeading: rewriteLeading, rewriteTrailing: rewriteTrailing,
                    inTransition: inTransition, trace: trace, attempt: attempt + 1, generation: generation
                )
            }
        }
        if inTransition() || Self.itemsAreGrowing(around: strip, in: bar) {
            trace("wait \(attempt)")
            return nextRound()
        }
        bar.layoutIfNeeded()
        trace("check \(attempt)")
        // The trailing group swept alone (#2411): the strip is hosted, the
        // trailing group is a `•••`.
        let trailingSwept = Self.showsOverflow(in: bar)
            || trailing().contains { $0.customView.map { $0.window == nil } ?? false }
        if isHosted, !trailingSwept {
            // Nothing swept: the same gap on both sides of the selector, as
            // the bar drew them (#2577) — or, with nothing after it, its
            // start where the budget put it (#2601, whatever `balances`).
            let current = budget()
            if current.correctsLead {
                guard correctLead(in: bar, budget: current) else { return }
                trace("lead")
            } else {
                guard balances, balanceGaps(in: bar, budget: current) else { return }
                trace("balance")
            }
            bar.setNeedsLayout()
        } else {
            guard narrowAfterOverflow(budget()) else { return }
            rewriteLeading()
            // A swept group is measured again only when it is handed back.
            if trailingSwept { rewriteTrailing() }
        }
        nextRound()
    }

    /// Whether the stack that owns `bar` is pushing, popping or presenting:
    /// its items are still moving, and no gap drawn now is the bar's.
    static func isInTransition(_ bar: UINavigationBar) -> Bool {
        (bar.delegate as? UINavigationController)?.transitionCoordinator != nil
    }

    /// Whether `view`, in `bar`, is drawn at another size than its own: an
    /// item growing into place (a scale on it or on its platter), so no gap
    /// drawn now is the bar's. False for a view the bar does not host (a
    /// swept strip is the overflow net's).
    static func isDrawnScaled(_ view: UIView, in bar: UIView) -> Bool {
        guard view.window != nil, view.isDescendant(of: bar) else { return false }
        let drawn = view.convert(view.bounds, to: bar)
        return abs(drawn.width - view.bounds.width) > 0.5 || abs(drawn.height - view.bounds.height) > 0.5
    }

    /// Whether the strip, or any control the bar shows (the bell, the
    /// trailing items), is drawn at another size than its own.
    static func itemsAreGrowing(around strip: UIView, in bar: UIView) -> Bool {
        if isDrawnScaled(strip, in: bar) { return true }
        func walk(_ view: UIView) -> Bool {
            // The strip's own insides (a pressed segment) are not the bar's.
            guard view.window != nil, !view.isHidden, view.alpha > 0.01, view !== strip else { return false }
            if view is UIControl, !strip.isDescendant(of: view), isDrawnScaled(view, in: bar) {
                return true
            }
            return view.subviews.contains(where: walk)
        }
        return walk(bar)
    }

    /// The most rounds `settle` runs, 0.1 s apart: 30 trims of `trimStep`
    /// reach 240pt, past the largest text size's miss.
    static let settleRounds = 30

    /// Whether `bar` shows UIKit's overflow control — the `•••` a group it
    /// cannot fit goes into, "More" to VoiceOver (as the selector's tests
    /// look for it).
    public static func showsOverflow(in bar: UIView) -> Bool {
        if bar.window != nil, !bar.isHidden, bar.accessibilityLabel == "More" { return true }
        return bar.subviews.contains { showsOverflow(in: $0) }
    }

    /// The gaps `bar` drew before and after the strip's platter, platter to
    /// platter (`BarSelectorGaps`) — nil unless the strip is in `bar` with
    /// an item on screen on each side.
    public func drawnGaps(in bar: UIView) -> (leading: CGFloat, trailing: CGFloat)? {
        guard isHosted, strip.isDescendant(of: bar),
              let gaps = BarSelectorGaps.measure(around: strip, in: bar)
        else { return nil }
        return (gaps.leading, gaps.trailing)
    }

    /// The bar swept the group into a `•••` all the same (its allowance is
    /// UIKit's, and not public): takes `trimStep` off the ceiling, re-fits,
    /// and mints a fresh item under the same identifier so the bar measures
    /// it again — the host writes its leading group with the new `item`.
    /// False, and nothing changed, once the strip is down to one bubble.
    ///
    /// ⚠️ **A STALE WIDTH IS RE-FITTED FIRST, WITHOUT A TRIM** (#2577): the
    /// bell's bubble grows after the first fit at the largest accessibility
    /// sizes (probed: 48 → 88pt at 402, the iPhone SE's group swept), so the
    /// strip states more than `budget` allows. Re-fitted to it and handed
    /// back as a fresh item, it fits; a trim on top would leave the right
    /// gap 24pt wide for good, since a balance never widens after a trim.
    ///
    /// ⚠️ **A SWEEP A BALANCE TIPPED STEPS BACK A POINT, NOT A TRIM**: UIKit's
    /// minimum gap is the leading spacing to the point (12 drew, 11 swept), so
    /// a balance a point too generous is answered a point narrower, and never
    /// wider again under that budget.
    @discardableResult
    public func narrowAfterOverflow(_ budget: BarSelectorBudget) -> Bool {
        let stated = strip.intrinsicContentSize.width
        if stated > ceiling(for: budget) + 0.5 {
            fit(budget, titleBudget: lastTitleBudget)
            item = BarItems.container(id: id, view: strip)
            return true
        }
        if balance > 0, balancedBudget?.isClose(to: budget) == true, stated > strip.intrinsicContentSize.height + 1 {
            balancedWidthCap = stated - 1
            fit(budget, titleBudget: lastTitleBudget)
            item = BarItems.container(id: id, view: strip)
            return true
        }
        if leadCorrection > 0, budget.correctsLead, leadBudget?.isClose(to: budget) == true {
            // A correction that tipped the group into a sweep: dropped, and
            // never widened again under this bar.
            leadCorrection = 0
            leadMayWiden = false
            fit(budget, titleBudget: lastTitleBudget)
            item = BarItems.container(id: id, view: strip)
            return true
        }
        guard ceiling(for: budget) > strip.intrinsicContentSize.height + 0.5 else { return false }
        balanceMayWiden = false
        trim += Self.trimStep
        fit(budget, titleBudget: lastTitleBudget)
        item = BarItems.container(id: id, view: strip)
        return true
    }
}

/// The room a navigation bar leaves its leading selector (#2337), and the
/// gap on each side of it (#2577) — the August arithmetic
/// (`navbar-leading-selector-collapse`, measured on iOS 26 at 375pt: 16pt
/// margins, 12pt between leading platters, a trailing group's items sharing
/// one pill at +27pt each after the first, at least 24pt between the two
/// groups), with iOS 27's numbers where they differ.
///
/// ⚠️ **THE AUGUST NUMBERS ALONE SWEPT THE WHOLE GROUP INTO A `•••`** on the
/// iPhone 18 Pro simulator (iOS 27.0): the bar kept room at its trailing end
/// even with no trailing item (`trailingReserve`), and a glyph's bubble was
/// 48pt there. Should a bar still sweep the group, the host narrows the
/// selector (`BarSelectorItem.narrowAfterOverflow`).
///
/// **THE PROBE (#2577, 2026-11-26)** — the selector's ceiling raised past the
/// room step by step, the inbox counting 44 / 8, the platters read off the
/// view hierarchy, on the iOS 27.2 simulators:
///
/// | | iPhone 18 Pro, 402pt | iPhone SE, 375pt |
/// |---|---|---|
/// | a glyph's platter (bell, compose) | 44 × 44 | 44 × 44 |
/// | bell → selector, as drawn | 12 | 12 |
/// | smallest gap before the trailing group, no `•••` | 12 (11 swept) | 12 (11 swept) |
/// | the bell at the largest accessibility size | 88 wide | swept by a stale fit (`narrowAfterOverflow`) |
///
/// - **So on iOS 27 UIKit lets the selector run to the compose item with the
///   leading spacing** (`interGroupGap` = `leadingGap`): the two gaps are the
///   same 12pt. Below that the bar sweeps the WHOLE group, the bell with the
///   selector, into a lone `•••`.
/// - A fixed space after the bell does not widen the leading gap on 27.2
///   (`UIBarButtonItem.fixedSpace(6)` and `(12)` drew the same 12pt), so the
///   other way to equal gaps — widening the left one — is not open there.
/// - **iOS 26: not measured** (no iOS 26 runtime locally; CI's hosts are
///   iOS 26). It keeps the August 24pt before the trailing group, which never
///   swept there, and no balance (`balancesGaps`): the gaps stay 12 / 24 on
///   iOS 26 rather than risk a `•••`.
/// - `platter` stays 48, an estimate on the safe side: the selector is
///   balanced on what the bar drew (`BarSelectorItem.balanceGaps`), so a
///   44pt bubble only leaves the first layout 8pt short.
///
/// **THE EDGE PROBE (#2601, 2026-11-29)** — NOTHING trailing (the own
/// profile's Posts and Channels past the threshold, `[🔔][selector]`): the
/// ceiling raised a point at a time (`-profile-bar-probe`,
/// `BarSelectorItem.debugProbeEdge`), on the iOS 27.2 simulators and the
/// owner's 440pt iPhone (2026-11-29, with this rule in place):
///
/// | | iPhone 18 Pro, 402pt | iPhone SE, 375pt | the owner's iPhone, 440pt |
/// |---|---|---|---|
/// | the bell's platter, as drawn (charged 49: its glyph + 2 × 12) | 16…60, 44 wide | 16…60, 44 wide | 20…64, 44 wide |
/// | bell → selector, as drawn | 12 | 12 | 12 |
/// | the platter's end to the bar's edge, the budget's 24pt reserve | 45 | 45 | — |
/// | the same, the reserve below and the bell corrected | 30 | 30 | 34 |
/// | smallest end gap still hosted | 28 (27 swept) | 28 (27 swept) | 32 |
///
/// - **With nothing trailing, UIKit keeps the leading spacing past its
///   margin** (16 + 12 = 28pt to the edge; 20 + 12 from 414pt): below that
///   it sweeps the whole group into a lone `•••`, as before a trailing
///   group. The platter can never run to the margin itself; the reserve is
///   that spacing and `edgeSafety` (`trailingGap`), and the bell's estimate
///   is corrected on what the bar draws (`BarSelectorItem.primeLead` before
///   the strip goes in, `correctLead` after): the platter ends 30pt from
///   the edge (34 at 440pt), 2pt off the sweep.
/// - **iOS 26: not measured**, as above: August's 24pt reserve and no
///   correction.
public struct BarSelectorBudget: Equatable, Sendable {
    /// The bar's margin at each end on a phone narrower than `wideBarWidth`.
    public static let barMargin: CGFloat = 16
    /// The bar's margin at each end from `wideBarWidth` up (#2591, probed on
    /// the owner's 440pt iPhone, 2026-11-28: the bell's platter began at 20,
    /// Select's ended at 420). Charged 16 there, the selector held at its
    /// ceiling was 4pt too wide and the bar swept Select into a `•••` on a
    /// pile's first show, with four pages.
    public static let wideBarMargin: CGFloat = 20
    /// UIKit's wide-phone layout margins start here (the Plus and Max sizes).
    public static let wideBarWidth: CGFloat = 414

    /// The bar's margin at each end for a bar `width` wide.
    public static func margin(forBarWidth width: CGFloat) -> CGFloat {
        width >= wideBarWidth ? wideBarMargin : barMargin
    }
    /// iOS 27.0's glass bubble (`BarItems.bubbleHeight`): the estimate. The
    /// iOS 27.2 simulator draws 44, as iOS 26 did.
    public static let platter: CGFloat = 48
    /// Between two leading platters, as drawn on iOS 26 and 27.
    public static let leadingGap: CGFloat = 12
    public static let sharedItemSpacing: CGFloat = 27
    /// What the bar keeps at its trailing end with nothing there, past its
    /// margin, where it was not probed (iOS 26): August's number.
    public static let trailingReserve: CGFloat = 24
    /// The points kept above the sweep at the trailing end with nothing
    /// there (#2601): the edge probe swept the group a point past the
    /// leading spacing.
    public static let edgeSafety: CGFloat = 2
    /// The smallest gap UIKit keeps before a trailing group on this OS (the
    /// probe, above): the leading spacing on iOS 27, August's 24 on iOS 26.
    public static var systemInterGroupGap: CGFloat {
        if #available(iOS 27, *) { leadingGap } else { 24 }
    }

    /// The navigation bar's width.
    public var barWidth: CGFloat
    /// The items before the selector (the bell, a back chevron), each in a
    /// platter of its own: their widths, a glyph's being `platter`.
    public var leadingWidths: [CGFloat]
    /// The trailing group's items, sharing one pill: their widths.
    public var trailingWidths: [CGFloat]
    /// The gap kept before the trailing group: `systemInterGroupGap` unless
    /// a test states one.
    public var interGroupGap: CGFloat

    public init(
        barWidth: CGFloat, leadingWidths: [CGFloat] = [], trailingWidths: [CGFloat] = [],
        interGroupGap: CGFloat = BarSelectorBudget.systemInterGroupGap
    ) {
        self.barWidth = barWidth
        self.leadingWidths = leadingWidths
        self.trailingWidths = trailingWidths
        self.interGroupGap = interGroupGap
    }

    /// Whether the selector alone can make its two gaps equal (#2577): an
    /// item leads it, a group trails it, and UIKit lets it run as close to
    /// that group as the leading spacing.
    public var balancesGaps: Bool {
        !leadingWidths.isEmpty && !trailingWidths.isEmpty && interGroupGap <= Self.leadingGap + 0.5
    }

    /// Whether a balance measured under this budget still holds under
    /// `other`: the same bar and items, each item's estimate within a couple
    /// of points (a glyph swapped for its badged variant), not a new text
    /// size or bar width.
    public func isClose(to other: BarSelectorBudget) -> Bool {
        func close(_ a: [CGFloat], _ b: [CGFloat]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) <= 2 }
        }
        return abs(barWidth - other.barWidth) < 0.5 && interGroupGap == other.interGroupGap
            && close(leadingWidths, other.leadingWidths) && close(trailingWidths, other.trailingWidths)
    }

    /// Whether UIKit lets the selector run to the leading spacing before a
    /// trailing group — iOS 27, the probe — which it also keeps past its
    /// margin with nothing trailing (#2601).
    private var keepsLeadingSpacing: Bool { interGroupGap <= Self.leadingGap + 0.5 }

    /// Whether the selector's start is corrected on what the bar drew
    /// (`BarSelectorItem.correctLead`, #2601): an item leads it, nothing
    /// trails it, on iOS 27.
    public var correctsLead: Bool {
        !leadingWidths.isEmpty && trailingWidths.isEmpty && keepsLeadingSpacing
    }

    /// The gap the budget leaves after the selector's platter: before the
    /// trailing group, or past the bar's margin without one — the leading
    /// spacing and `edgeSafety` on iOS 27 (the edge probe), August's
    /// `trailingReserve` elsewhere.
    public var trailingGap: CGFloat {
        guard trailingWidths.isEmpty else { return interGroupGap }
        return keepsLeadingSpacing ? Self.leadingGap + Self.edgeSafety : Self.trailingReserve
    }

    /// Where the selector's platter starts, from the bar's leading edge: the
    /// margin, then each leading item's estimate and the gap after it.
    public var selectorStart: CGFloat {
        Self.margin(forBarWidth: barWidth)
            + leadingWidths.reduce(CGFloat.zero) { $0 + max(Self.platter, $1) + Self.leadingGap }
    }

    /// The width the selector's PLATTER may take.
    public var room: CGFloat {
        var trailing = trailingWidths.reduce(CGFloat.zero) { $0 + max(Self.platter, $1) }
        if !trailingWidths.isEmpty {
            trailing += Self.sharedItemSpacing * CGFloat(trailingWidths.count - 1)
        }
        trailing += trailingGap
        return barWidth - Self.margin(forBarWidth: barWidth) - selectorStart - trailing
    }

    /// The strip VIEW's ceiling: the room less the platter's ring on each
    /// side, and never below one bubble (`bubble`, the strip's height) —
    /// demanding more than the bar has is how a group becomes a `•••`.
    public func selectorCeiling(bubble: CGFloat, ring: CGFloat) -> CGFloat {
        max(bubble, (room - ring * 2).rounded(.down))
    }

    /// What an item takes in the bar: a custom view its width, a glyph its
    /// bubble — the glyph and `imageInset` each side, never less than a
    /// platter; a titled item its word and `titleInset` each side (#2475).
    ///
    /// ⚠️ **A GLYPH SIZED BY A TEXT STYLE GROWS WITH THE TEXT SIZE** (#2411):
    /// the shell's bell (`textStyle: .body`, `.large`) is a bubble about
    /// 89pt wide at the largest accessibility size on an iPhone 18 Pro, not
    /// 48. Charged a platter, it left the selector room the bar did not
    /// have, and the compose item went into a `•••`.
    @MainActor
    public static func width(of item: UIBarButtonItem) -> CGFloat {
        guard let custom = item.customView else {
            // A titled item (the profile's Select / Done, #2475): its word
            // at the bar's semibold body, and the bubble's inset each side.
            if item.image == nil, let title = item.title, !title.isEmpty {
                let font = UIFont.scaledFont(forTextStyle: .body, weight: .semibold)
                let word = (title as NSString).size(withAttributes: [.font: font]).width
                return max(platter, ceil(word) + titleInset * 2)
            }
            guard let image = item.image else { return platter }
            return max(platter, ceil(image.size.width) + imageInset * 2)
        }
        let intrinsic = custom.intrinsicContentSize.width
        let view = intrinsic > 0 ? intrinsic : max(platter, custom.bounds.width)
        // ⚠️ THE BAR'S GLASS RUNS PAST A CUSTOM VIEW (#2475, probed on the
        // iOS 27.2 simulator, 2026-11-28): Select's 72pt view sat in an 80pt
        // platter, 4pt a side, as the selector's own does
        // (`SelectorHosting.platter`). Charged the view alone, the strip was
        // 8pt too wide on a tab's first show and the bar swept Select into a
        // `•••` until the settle loop trimmed it. A view that draws its own
        // capsule has no platter around it.
        return item.hidesSharedBackground ? view : view + 2 * SelectorCapsuleMetrics.platterOverhang
    }

    /// The room a bubble keeps each side of its glyph.
    public static let imageInset: CGFloat = 12
    /// The room a bubble keeps each side of its word — a little more than a
    /// glyph's, on the safe side: the bar's own is not public.
    public static let titleInset: CGFloat = 16
}

/// The gaps a bar DREW either side of its selector (#2577), platter to
/// platter: what `BarSelectorItem.balanceGaps` makes equal.
///
/// The neighbours are found by ROLE, never by class name: the controls
/// UIKit draws a bar's items with (a stock item's button, a custom view
/// that is a control), on the strip's row, outside it — the nearest one
/// wholly before it and the nearest one wholly after it. Each platter is
/// found by SHAPE (`SelectorHosting.measuredPlatterOverhang`): the nearest
/// ancestor larger than the view and centred on it.
struct BarSelectorGaps: Equatable {
    var leading: CGFloat
    var trailing: CGFloat

    /// Nil unless both neighbours are on screen.
    @MainActor
    static func measure(around strip: UIView, in bar: UIView) -> BarSelectorGaps? {
        let row = platters(around: strip, in: bar)
        guard let lead = row.lead, let trail = row.trail else { return nil }
        return BarSelectorGaps(leading: row.selector.minX - lead.maxX, trailing: trail.minX - row.selector.maxX)
    }

    /// The strip's platter and its neighbours' — the nearest control wholly
    /// before it and the nearest wholly after it, on its row — in `bar`'s
    /// space, nil where there is none.
    @MainActor
    static func platters(around strip: UIView, in bar: UIView) -> (selector: CGRect, lead: CGRect?, trail: CGRect?) {
        let selector = platter(of: strip, in: bar)
        var lead: (view: UIView, frame: CGRect)?
        var trail: (view: UIView, frame: CGRect)?
        func walk(_ view: UIView) {
            guard view.window != nil, !view.isHidden, view.alpha > 0.01, view !== strip else { return }
            if view is UIControl, !strip.isDescendant(of: view) {
                let frame = view.convert(view.bounds, to: bar)
                // On the strip's row: the search field stacked under the bar
                // is a control too.
                if frame.width >= 1, frame.minY < selector.midY, frame.maxY > selector.midY {
                    // The outermost control wins a tie (visited first): a
                    // stock item's button holds a narrower one.
                    if frame.maxX <= selector.minX + 0.5, frame.maxX > (lead?.frame.maxX ?? -.infinity) {
                        lead = (view, frame)
                    }
                    if frame.minX >= selector.maxX - 0.5, frame.minX < (trail?.frame.minX ?? .infinity) {
                        trail = (view, frame)
                    }
                }
            }
            view.subviews.forEach(walk)
        }
        walk(bar)
        return (selector, lead.map { platter(of: $0.view, in: bar) }, trail.map { platter(of: $0.view, in: bar) })
    }

    /// Where the bar's leading group ends, platter included, in `bar`'s
    /// space: its first `items` controls on the leading half, on the row of
    /// the outermost one — nil when the bar shows fewer. Read before a
    /// selector goes in after them (`BarSelectorItem.primeLead`).
    @MainActor
    static func leadingEnd(in bar: UIView, items: Int) -> CGFloat? {
        guard items > 0, bar.window != nil, !bar.isHidden else { return nil }
        var controls: [CGRect] = []
        func walk(_ view: UIView) {
            guard view.window != nil, !view.isHidden, view.alpha > 0.01 else { return }
            if view is UIControl {
                let frame = platter(of: view, in: bar)
                if frame.width >= 1, frame.minX < bar.bounds.midX { controls.append(frame) }
            }
            view.subviews.forEach(walk)
        }
        walk(bar)
        guard let outermost = controls.min(by: { $0.minX < $1.minX }) else { return nil }
        // On its row (a search field stacked under the bar is a control
        // too), the outer of nested controls counted once.
        let row = controls.filter { $0.minY < outermost.midY && $0.maxY > outermost.midY }
        var platters: [CGRect] = []
        for frame in row.sorted(by: { $0.width > $1.width })
        where !platters.contains(where: { $0.insetBy(dx: -0.5, dy: -0.5).contains(frame) }) {
            platters.append(frame)
        }
        guard platters.count >= items else { return nil }
        return platters.sorted { $0.minX < $1.minX }[items - 1].maxX
    }

    /// `view`'s glass in `bar`'s space: its frame grown by the platter's
    /// ring, or the frame itself when nothing around it looks like one.
    @MainActor
    static func platter(of view: UIView, in bar: UIView) -> CGRect {
        let ring = SelectorHosting.measuredPlatterOverhang(around: view) ?? .zero
        return view.convert(view.bounds, to: bar).insetBy(dx: -ring.width, dy: -ring.height)
    }
}
