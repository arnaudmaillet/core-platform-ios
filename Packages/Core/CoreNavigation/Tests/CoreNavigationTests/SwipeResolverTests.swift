import CoreGraphics
import DesignSystem
import Testing
import UIKit
@testable import CoreNavigation

/// The swipe contract's resolver (design doc 0018): which level of the order
/// takes a drag, the owner's rule (an edge that passes through is read as
/// its interior), `block`, the fixed rules F1 and F2, the equivalents, the
/// table's validation and the slot classifier. Pure: no window, no view.
struct SwipeResolverTests {
    // MARK: - Fixtures

    private static let refresh = SwipeAction(.refresh, equivalent: .accessibilityAction("Refresh"))
    private static let nextTab = SwipeAction(.switchTab(.next), equivalent: .tabBar)
    private static let nextPage = SwipeAction(.page(.next), equivalent: .accessibilityAction("Next post"))
    private static let panel = SwipeAction(.openPanel, equivalent: .control("Side list"))

    private static let tabRoot = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous, .next]))
    private static let pushed = SwipeContext(place: .pushed, back: .available(.native))
    private static let presented = SwipeContext(place: .presented, closesDownward: true)
    private static let drawer = SwipeContext(place: .drawer)

    private func resolve(
        _ slot: SwipeSlot,
        content: SwipeContent = .none,
        screen: SwipeTable = SwipeTable(),
        context: SwipeContext
    ) -> SwipeResolution {
        SwipeResolver.resolve(slot, content: content, screen: screen, context: context)
    }

    private func resolution(_ winner: SwipeResolution.Winner, _ level: SwipeResolution.Level) -> SwipeResolution {
        SwipeResolution(winner: winner, level: level)
    }

    // MARK: - Every level wins when those above are silent

    @Test func contentThatOwnsItsDragBeatsEveryLevelBelowIt() {
        let screen = SwipeTable([.fromLeadingEdge: .block(reason: "edge"), .rightward: .action(Self.nextPage)])
        #expect(resolve(.fromLeadingEdge, content: .owns, screen: screen, context: Self.tabRoot)
            == resolution(.content, .content))
        #expect(resolve(.fromLeadingEdge, content: .owns, context: Self.pushed) == resolution(.content, .content),
                "F1 loses only to owning content")
        #expect(resolve(.downward, content: .owns, context: Self.presented) == resolution(.content, .content))
    }

    @Test func aPushedScreensLeadingEdgeIsBackByTheFixedRule() {
        #expect(resolve(.fromLeadingEdge, context: Self.pushed) == resolution(.action(.back), .fixedRule))
        let own = SwipeContext(place: .pushed, back: .available(.own))
        #expect(resolve(.fromLeadingEdge, context: own) == resolution(.action(.back), .fixedRule),
                "an .ownGesture screen's own close carries the same back")
    }

    @Test func anEdgeActionWinsWhenNothingOwnsTheDrag() {
        let screen = SwipeTable([.fromTrailingEdge: .action(Self.nextTab), .leftward: .block(reason: "map canvas")])
        #expect(resolve(.fromTrailingEdge, screen: screen, context: Self.tabRoot)
            == resolution(.action(.switchTab(.next)), .edgeSlot))
    }

    @Test func scrollingContentWinsBelowTheEdges() {
        #expect(resolve(.leftward, content: .scrolls, context: Self.tabRoot) == resolution(.content, .content))
        let screen = SwipeTable([.downward: .action(Self.refresh)])
        #expect(resolve(.downward, content: .scrolls, screen: screen, context: Self.tabRoot)
            == resolution(.content, .content), "a list not at its top scrolls before it refreshes")
    }

    @Test func anInteriorActionWinsWhenNoContentScrolls() {
        let screen = SwipeTable([.downward: .action(Self.refresh)])
        #expect(resolve(.downward, screen: screen, context: Self.tabRoot)
            == resolution(.action(.refresh), .interiorSlot))
    }

    @Test func eachContainerAnswersWhatTheScreenLeaves() {
        #expect(resolve(.leftward, context: Self.tabRoot) == resolution(.action(.switchTab(.next)), .container))
        #expect(resolve(.rightward, context: Self.tabRoot) == resolution(.action(.switchTab(.previous)), .container))
        #expect(resolve(.rightward, context: Self.pushed) == resolution(.action(.back), .container),
                "UIKit's full-surface pop")
        #expect(resolve(.downward, context: Self.presented) == resolution(.action(.close), .container))
        #expect(resolve(.leftward, context: Self.drawer) == resolution(.action(.close), .container))
        #expect(resolve(.rightward, context: Self.drawer) == resolution(.action(.close), .container),
                "the rightward overshoot is the close drag's own band")
    }

    @Test func nothingAnsweringLeavesTheRubberBand() {
        #expect(resolve(.upward, context: Self.tabRoot) == resolution(.rubberBand, .rubberBand))
        #expect(resolve(.leftward, context: Self.pushed) == resolution(.rubberBand, .rubberBand))
        #expect(resolve(.downward, context: Self.drawer) == resolution(.rubberBand, .rubberBand))
        let unclosable = SwipeContext(place: .presented, closesDownward: false)
        #expect(resolve(.downward, context: unclosable) == resolution(.rubberBand, .rubberBand))
    }

    // MARK: - The owner's rule

    @Test func anEdgeThatPassesThroughIsReadAsItsInterior() {
        let screen = SwipeTable([.rightward: .action(Self.nextPage), .leftward: .block(reason: "select mode")])
        #expect(resolve(.fromLeadingEdge, screen: screen, context: Self.tabRoot)
            == resolution(.action(.page(.next)), .interiorSlot))
        #expect(resolve(.fromTrailingEdge, screen: screen, context: Self.tabRoot)
            == resolution(.block(reason: "select mode"), .interiorSlot))
    }

    @Test func anEdgeAndAnInteriorThatPassThroughReachTheContainer() {
        #expect(resolve(.fromTrailingEdge, context: Self.tabRoot) == resolution(.action(.switchTab(.next)), .container))
        #expect(resolve(.fromLeadingEdge, context: Self.tabRoot)
            == resolution(.action(.switchTab(.previous)), .container))
        #expect(resolve(.fromTrailingEdge, context: Self.drawer) == resolution(.action(.close), .container))
    }

    @Test func anEdgeThatPassesThroughLeavesScrollingContentItsDrag() {
        #expect(resolve(.fromTrailingEdge, content: .scrolls, context: Self.tabRoot) == resolution(.content, .content))
        let screen = SwipeTable([.leftward: .action(Self.nextPage)])
        #expect(resolve(.fromTrailingEdge, content: .scrolls, screen: screen, context: Self.tabRoot)
            == resolution(.content, .content), "the interior is read after the content, never before it")
    }

    @Test func anEdgeThatActsBeatsScrollingContent() {
        let screen = SwipeTable([.fromTrailingEdge: .action(Self.panel)])
        #expect(resolve(.fromTrailingEdge, content: .scrolls, screen: screen, context: Self.pushed)
            == resolution(.action(.openPanel), .edgeSlot), "the edge over a carousel")
    }

    // MARK: - Block

    @Test func anEdgeBlockHoldsOffTheInteriorAction() {
        let screen = SwipeTable([.fromTrailingEdge: .block(reason: "column"), .leftward: .action(Self.nextPage)])
        #expect(resolve(.fromTrailingEdge, screen: screen, context: Self.tabRoot)
            == resolution(.block(reason: "column"), .edgeSlot))
        #expect(resolve(.leftward, screen: screen, context: Self.tabRoot)
            == resolution(.action(.page(.next)), .interiorSlot), "the interior itself still acts")
    }

    @Test func anInteriorBlockHoldsOffAnAvailableTabSwitch() {
        let screen = SwipeTable([.leftward: .block(reason: "search covers the pager")])
        #expect(resolve(.leftward, screen: screen, context: Self.tabRoot)
            == resolution(.block(reason: "search covers the pager"), .interiorSlot))
        #expect(resolve(.rightward, screen: screen, context: Self.tabRoot)
            == resolution(.action(.switchTab(.previous)), .container), "only the slot it names")
    }

    @Test func aBlockHoldsOffAPresentedScreensClose() {
        let screen = SwipeTable([.downward: .block(reason: "work would be lost")])
        #expect(resolve(.downward, screen: screen, context: Self.presented)
            == resolution(.block(reason: "work would be lost"), .interiorSlot))
    }

    // MARK: - Fixed rules

    @Test func f1BeatsTheTablesEdgeAndScrollingContent() {
        let screen = SwipeTable([.fromLeadingEdge: .action(Self.panel), .rightward: .action(Self.nextPage)])
        #expect(resolve(.fromLeadingEdge, screen: screen, context: Self.pushed)
            == resolution(.action(.back), .fixedRule), "the table is not read for a pushed screen's leading edge")
        #expect(resolve(.fromLeadingEdge, content: .scrolls, context: Self.pushed)
            == resolution(.action(.back), .fixedRule), "a carousel at the left edge gives back's strip up")
        #expect(resolve(.fromLeadingEdge, content: .owns, context: Self.pushed) == resolution(.content, .content))
    }

    @Test func f1HeldIsABlockNotAPassThrough() {
        let held = SwipeContext(place: .pushed, back: .held(reason: "mid-transition"))
        let screen = SwipeTable([.rightward: .action(Self.nextPage)])
        #expect(resolve(.fromLeadingEdge, screen: screen, context: held)
            == resolution(.block(reason: "mid-transition"), .fixedRule), "nothing below takes a held edge")
        #expect(resolve(.rightward, context: held) == resolution(.block(reason: "mid-transition"), .container),
                "the full-surface pop is held too")
    }

    @Test func f1AppliesToPushedScreensOnly() {
        let screen = SwipeTable([.fromLeadingEdge: .block(reason: "root edge")])
        #expect(resolve(.fromLeadingEdge, screen: screen, context: Self.tabRoot)
            == resolution(.block(reason: "root edge"), .edgeSlot))
        #expect(resolve(.fromLeadingEdge, context: Self.presented) == resolution(.rubberBand, .rubberBand))
    }

    @Test func f2ClosesWhatClosesDownwardUnlessTheScreenEscapesIt() {
        #expect(resolve(.downward, context: Self.presented) == resolution(.action(.close), .container),
                "passThrough → close")
        let blocked = SwipeTable([.downward: .block(reason: "asks first")])
        #expect(resolve(.downward, screen: blocked, context: Self.presented)
            == resolution(.block(reason: "asks first"), .interiorSlot))
        #expect(resolve(.downward, content: .scrolls, context: Self.presented) == resolution(.content, .content))
        let previous = SwipeAction(.page(.previous), equivalent: .accessibilityAction("Previous post"))
        let previousPost = SwipeTable([.downward: .action(previous)])
        #expect(resolve(.downward, screen: previousPost, context: Self.presented)
            == resolution(.action(.page(.previous)), .interiorSlot), "its own interior action")
        let fullScreen = SwipeContext(place: .pushed, back: .available(.own), closesDownward: true)
        #expect(resolve(.downward, context: fullScreen) == resolution(.action(.close), .container),
                "a full-screen pushed screen closes downward too")
    }

    // MARK: - The tab switch is the container's

    @Test func aScreensTabSwitchPassesThroughWhenTheShellHasNone() {
        let screen = SwipeTable([.fromTrailingEdge: .action(Self.nextTab), .leftward: .block(reason: "map canvas")])
        let unavailable = SwipeContext(place: .tabRoot, tabSwitch: .unavailable)
        #expect(resolve(.fromTrailingEdge, screen: screen, context: unavailable)
            == resolution(.block(reason: "map canvas"), .interiorSlot), "something presented: the edge reads as ← in")
        #expect(resolve(.leftward, context: unavailable) == resolution(.rubberBand, .rubberBand))
        #expect(resolve(.rightward, context: unavailable) == resolution(.rubberBand, .rubberBand))
    }

    @Test func withNoTabBesideNothingAnswersAndTheContentBands() {
        let last = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous]))
        #expect(resolve(.leftward, context: last) == resolution(.rubberBand, .rubberBand), "past the last tab (Q4)")
        #expect(resolve(.rightward, context: last) == resolution(.action(.switchTab(.previous)), .container))
        let screen = SwipeTable([.fromTrailingEdge: .action(Self.nextTab)])
        #expect(resolve(.fromTrailingEdge, screen: screen, context: last) == resolution(.rubberBand, .rubberBand))
    }

    // MARK: - Equivalents

    @Test func everyContainerActionCarriesItsEquivalent() {
        let contexts = [
            Self.tabRoot, Self.pushed, Self.presented, Self.drawer,
            SwipeContext(place: .pushed, back: .available(.own), closesDownward: true)
        ]
        var actions = 0
        for context in contexts {
            for slot in SwipeSlot.allCases {
                guard case .action(let action) = SwipeResolver.containerAnswer(for: slot, context: context)
                else { continue }
                actions += 1
                switch action.kind {
                case .switchTab: #expect(action.equivalent == .tabBar)
                case .back: #expect(action.equivalent == .backButton)
                case .close: #expect(action.equivalent == .accessibilityEscape)
                default: Issue.record("a container action the contract does not name: \(action.kind)")
                }
            }
        }
        #expect(actions == 14, "every container action was visited")
    }

    @Test func aScreenActionKeepsTheEquivalentItWasBuiltWith() {
        #expect(Self.refresh.equivalent == .accessibilityAction("Refresh"))
        #expect(SwipeAction(.close, equivalent: .control("Close notifications")).equivalent
            == .control("Close notifications"))
    }

    @Test func validationRejectsAPanelOnATabRootsHorizontalSlots() {
        let screen = SwipeTable([
            .fromLeadingEdge: .action(Self.panel), .rightward: .action(Self.panel), .downward: .action(Self.panel)
        ])
        #expect(screen.violations(at: .tabRoot)
            == [.opensPanelOnTabRoot(.fromLeadingEdge), .opensPanelOnTabRoot(.rightward)],
                "decision 11: the drawer opens by the bell only")
        #expect(screen.violations(at: .presented).isEmpty)
    }

    @Test func validationRejectsAnyEntryOnAPushedScreensLeadingEdge() {
        #expect(SwipeTable([.fromLeadingEdge: .block(reason: "x")]).violations(at: .pushed) == [.setsPushedLeadingEdge])
        #expect(SwipeTable([.fromLeadingEdge: .action(Self.refresh)]).violations(at: .pushed)
            == [.setsPushedLeadingEdge])
        #expect(SwipeTable([.rightward: .action(Self.nextPage)]).violations(at: .pushed).isEmpty)
        #expect(SwipeTable([.fromLeadingEdge: .block(reason: "x")]).violations(at: .tabRoot).isEmpty)
    }

    @Test func aTableIsPassThroughUnlessSet() {
        var table = SwipeTable()
        for slot in SwipeSlot.allCases { #expect(table[slot] == .passThrough) }
        table[.upward] = .block(reason: "x")
        #expect(table[.upward] == .block(reason: "x"))
        table[.upward] = .passThrough
        #expect(table == SwipeTable())
        #expect(SwipeTable([.upward: .passThrough]) == SwipeTable(), "a table that answers alike is equal")
    }

    // MARK: - Slots

    private static let bounds = CGRect(x: 0, y: 0, width: 400, height: 800)
    private static let right = CGPoint(x: 800, y: 0)
    private static let left = CGPoint(x: -800, y: 0)

    private func slot(
        _ x: CGFloat, _ velocity: CGPoint, rtl: Bool = false,
        trailing: CGFloat = PagedScreenDismissalPolicy.edgeZone
    ) -> SwipeSlot? {
        SwipeSlot.classify(
            origin: CGPoint(x: x, y: 400), velocity: velocity, bounds: Self.bounds,
            layoutDirection: rtl ? .rightToLeft : .leftToRight, trailingEdgeWidth: trailing
        )
    }

    @Test func bothStripsAre28PointsWide() {
        #expect(PagedScreenDismissalPolicy.edgeZone == 28)
        #expect(slot(28, Self.right) == .fromLeadingEdge)
        #expect(slot(29, Self.right) == .rightward)
        #expect(slot(372, Self.left) == .fromTrailingEdge)
        #expect(slot(371, Self.left) == .leftward)
    }

    @Test func aScreenMayDeclareThe44PointTrailingStrip() {
        let wide = PagedScreenDismissalPolicy.trailingEdgeZone
        #expect(wide == 44)
        #expect(slot(356, Self.left, trailing: wide) == .fromTrailingEdge)
        #expect(slot(355, Self.left, trailing: wide) == .leftward)
        #expect(slot(29, Self.right, trailing: wide) == .rightward, "the leading strip stays 28 pt")
    }

    @Test func rightToLeftMirrorsTheSlots() {
        #expect(slot(380, Self.left, rtl: true) == .fromLeadingEdge, "the leading edge is on the right")
        #expect(slot(20, Self.right, rtl: true) == .fromTrailingEdge)
        #expect(slot(200, Self.left, rtl: true) == .rightward, "towards the trailing edge, in reading terms")
        #expect(slot(200, Self.right, rtl: true) == .leftward)
    }

    @Test func aVerticalDragFromAnEdgeIsAnInteriorSlot() {
        #expect(slot(5, CGPoint(x: 100, y: 600)) == .downward)
        #expect(slot(395, CGPoint(x: -100, y: -600)) == .upward)
        #expect(slot(200, CGPoint(x: 300, y: 300)) == .downward, "a tie reads vertical")
        #expect(slot(200, .zero) == nil, "no direction yet")
    }

    @Test func theTwoSlotsThatCannotBeDrawnFoldIntoTheInterior() {
        #expect(slot(5, Self.left) == .leftward, "← from the leading edge")
        #expect(slot(395, Self.right) == .rightward, "→ from the trailing edge")
        #expect(SwipeSlot.fromLeadingEdge.interior == .rightward)
        #expect(SwipeSlot.fromTrailingEdge.interior == .leftward)
        let edges: [SwipeSlot] = SwipeSlot.allCases.filter { $0.isEdge }
        let expected: [SwipeSlot] = [.fromLeadingEdge, .fromTrailingEdge]
        #expect(edges == expected)
    }
}
