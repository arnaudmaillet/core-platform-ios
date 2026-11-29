#if DEBUG
import UIKit

/// The probe behind `BarSelectorBudget`'s trailing reserve (#2601), the way
/// #2577 probed the gap before a trailing group: the selector's ceiling is
/// raised a point at a time past what the budget allows, the bar laid out
/// after each step, and the platters it DREW read off the view hierarchy,
/// until the bar sweeps the group into a `•••`.
///
/// Every step logs one `BAR-PROBE step` line; the run ends with one
/// `BAR-PROBE result` line — the smallest gap the bar kept at its trailing
/// end with the group still hosted, and the leading item's drawn platter
/// (the budget charges a glyph `BarSelectorBudget.platter`). The strip is
/// then fitted back and handed over as a fresh item (`restore`).
extension BarSelectorItem {
    /// Runs the probe in `bar`, under the budget the host fits with.
    public func debugProbeEdge(
        in bar: UINavigationBar,
        budget: @escaping @MainActor () -> BarSelectorBudget,
        restore: @escaping @MainActor () -> Void,
        log: @escaping @MainActor (String) -> Void = { print($0) }
    ) {
        debugProbeExtra = 0
        bar.layoutIfNeeded()
        let first = debugEdgeReading(in: bar, budget: budget())
        log("BAR-PROBE step " + first.line)
        debugProbeStep(1, in: bar, last: first, budget: budget, restore: restore, log: log)
    }

    /// The most steps a probe takes, a point each.
    static let debugProbeSteps = 80

    private func debugProbeStep(
        _ step: Int,
        in bar: UINavigationBar,
        last: DebugEdgeReading,
        budget: @escaping @MainActor () -> BarSelectorBudget,
        restore: @escaping @MainActor () -> Void,
        log: @escaping @MainActor (String) -> Void
    ) {
        debugProbeExtra = CGFloat(step)
        fit(budget())
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak bar] in
            guard let self, let bar else { return }
            bar.layoutIfNeeded()
            let reading = debugEdgeReading(in: bar, budget: budget())
            log("BAR-PROBE step " + reading.line)
            guard reading.swept || step >= Self.debugProbeSteps else {
                debugProbeStep(step + 1, in: bar, last: reading, budget: budget, restore: restore, log: log)
                return
            }
            log(String(
                format: "BAR-PROBE result barWidth=%.0f margin=%.0f minEdgeGap=%.1f leadPlatter=%.1f "
                    + "leadStart=%.1f leadGap=%.1f budgetEdgeGap=%.1f sweptAtExtra=%@",
                last.barWidth, last.margin, last.edgeGap, last.leadWidth, last.leadStart, last.leadGap,
                debugBudgetEdgeGap(budget()), reading.swept ? "\(step)" : "none"
            ))
            debugProbeExtra = 0
            narrowAfterOverflow(budget())
            restore()
        }
    }

    /// The gap the budget alone leaves at the trailing end, to the bar's
    /// edge: its margin and its reserve.
    private func debugBudgetEdgeGap(_ budget: BarSelectorBudget) -> CGFloat {
        BarSelectorBudget.margin(forBarWidth: budget.barWidth) + budget.trailingGap
    }

    private func debugEdgeReading(in bar: UIView, budget: BarSelectorBudget) -> DebugEdgeReading {
        let row = BarSelectorGaps.platters(around: strip, in: bar)
        let lead = row.lead ?? .null
        return DebugEdgeReading(
            barWidth: bar.bounds.width,
            margin: BarSelectorBudget.margin(forBarWidth: bar.bounds.width),
            extra: debugProbeExtra,
            stated: strip.intrinsicContentSize.width,
            drawn: strip.bounds.width,
            selector: row.selector,
            lead: lead,
            trail: row.trail,
            hosted: isHosted,
            overflow: Self.showsOverflow(in: bar)
        )
    }
}

/// One step's reading: the platters as drawn, in the bar's space.
struct DebugEdgeReading {
    var barWidth: CGFloat
    var margin: CGFloat
    var extra: CGFloat
    var stated: CGFloat
    var drawn: CGFloat
    var selector: CGRect
    var lead: CGRect
    var trail: CGRect?
    var hosted: Bool
    var overflow: Bool

    var swept: Bool { !hosted || overflow }
    /// From the selector's platter to the bar's trailing edge.
    var edgeGap: CGFloat { barWidth - selector.maxX }
    var leadWidth: CGFloat { lead.isNull ? 0 : lead.width }
    var leadStart: CGFloat { lead.isNull ? 0 : lead.minX }
    var leadGap: CGFloat { lead.isNull ? 0 : selector.minX - lead.maxX }

    var line: String {
        String(
            format: "extra=%.0f stated=%.1f drawn=%.1f lead=[%.1f,%.1f] selector=[%.1f,%.1f] "
                + "edgeGap=%.1f trail=%@ hosted=%@ overflow=%@",
            extra, stated, drawn, leadStart, lead.isNull ? 0 : lead.maxX, selector.minX, selector.maxX,
            edgeGap, trail.map { String(format: "%.1f", $0.minX) } ?? "none",
            hosted ? "yes" : "NO", overflow ? "YES" : "no"
        )
    }
}
#endif
