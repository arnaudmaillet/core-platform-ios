import UIKit

/// A bar's bottom edge over a list: UIKit's own SOFT scroll edge effect,
/// with the bar standing over the list's foot as the edge's pocket (#2743).
/// The comments sheet's composer wore it first (#2087,
/// `PostDetailSheetEdges`); the conversation's (#2743), the text page's
/// (#2744) and the sheet's detached composer (#2745) wear the same one, so
/// the inbox, a conversation, a text page and the comments sheet all end on
/// one material.
///
/// ## The mechanics (`BottomEdgeBlurView`)
///
/// - A scroll view's bottom edge draws nothing on its own: a view registered
///   with `UIScrollEdgeElementContainerInteraction` over that edge is what
///   makes UIKit draw it. Here the bar is that view; it holds content (its
///   field, its glyphs), which UIKit needs to see before it draws.
/// - `.soft` is the gradient: a variable blur, full at the foot and easing
///   to nothing upward, over no veil. `.automatic` and `.hard` draw a flat
///   tinted band with a hard top edge.
///
/// ⚠️ NEVER A HAND-BUILT FROST UNDER A BAR (#2743, the owner 2026-12-05).
/// A masked material reads as non-native, and the veil a blur over a white
/// page "needed" washed every row and picture under the composer to a pale
/// grey-white.
///
/// ⚠️ ON A WINDOW, NOT BEFORE: touching an edge effect materialises Liquid
/// Glass machinery (`StatusBarBlurView`). `wear` runs once; later calls do
/// nothing.
@MainActor
public final class SoftBottomEdge {
    private let interaction = UIScrollEdgeElementContainerInteraction()
    /// Every list the bar may stand over: each wears the soft style.
    private var scrollViews: [UIScrollView] = []

    /// Whether the edge is worn (`wear`).
    public private(set) var isWorn = false
    /// Whether the lists show their bottom edge (`setShown`).
    public private(set) var isShown = true

    public init() {}

    /// The view standing as the edge's pocket, once worn: the bar, or the
    /// view it was handed to (`move(to:)`).
    public var pocket: UIView? { interaction.view }
    /// The list the pocket stands over.
    public var scrollView: UIScrollView? { interaction.scrollView }

    /// Wears the edge: every list in `scrollViews` gets the soft style, and
    /// `pocket` stands over `visible`'s bottom edge. Once, on a window.
    public func wear(pocket: UIView, over scrollViews: [UIScrollView], visible: UIScrollView) {
        guard !isWorn else { return }
        isWorn = true
        self.scrollViews = scrollViews
        for scrollView in scrollViews {
            scrollView.bottomEdgeEffect.style = .soft
            scrollView.bottomEdgeEffect.isHidden = !isShown
        }
        interaction.edge = .bottom
        interaction.scrollView = visible
        pocket.addInteraction(interaction)
    }

    /// A pocket for a page with no bar of its own at its foot: a clear view
    /// over the zone the edge covers. ⚠️ It holds content, a clear one-space
    /// label, or UIKit draws no edge (`BottomEdgeBlurView`).
    public static func clearPocket() -> UIView {
        let pocket = UIView()
        pocket.isUserInteractionEnabled = false
        pocket.accessibilityElementsHidden = true
        let element = UILabel()
        element.text = " "
        element.textColor = .clear
        element.isAccessibilityElement = false
        pocket.addSubview(element)
        return pocket
    }

    /// The list on screen changed (a pager's tab): the pocket stands over
    /// it. Before `wear`, nothing.
    public func follow(_ scrollView: UIScrollView) {
        guard isWorn, interaction.scrollView !== scrollView else { return }
        interaction.scrollView = scrollView
    }

    /// Another view stands as the pocket — a bar that stands in for the
    /// bar for a while (a channel's reader bar, a composer detached over the
    /// keys) — or the bar takes it back. Before `wear`, nothing.
    public func move(to pocket: UIView) {
        guard isWorn, interaction.view !== pocket else { return }
        interaction.view?.removeInteraction(interaction)
        pocket.addInteraction(interaction)
    }

    /// Shows or hides the lists' bottom edge: hidden where no bar stands
    /// over them (outside a text page's engaged context, under a composer an
    /// unavailable post took away). Kept for `wear` when called before it.
    public func setShown(_ shown: Bool) {
        isShown = shown
        guard isWorn else { return }
        for scrollView in scrollViews where scrollView.bottomEdgeEffect.isHidden == shown {
            scrollView.bottomEdgeEffect.isHidden = !shown
        }
    }
}
