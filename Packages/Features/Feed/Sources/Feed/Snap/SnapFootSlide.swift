import CoreNavigation
import DesignSystem
import UIKit

/// THE FOOT OF A MEDIA POST DRIVES ITS STRIP (#3276, the owner 2027-01-01): a
/// horizontal slide that starts anywhere from the top of the author's line down
/// to the strip is the strip's scrub or browse, relative
/// (`SnapMediaPageBarView.relativeDrag`).
///
/// ```
///   Tried the new ramen place…                     a slide here goes back
///   ┌──────────────────────────────────────────┐
///   │ (◉) Noah Brandt        ♥    ☆    ↗   [♪] │   one zone
///   │     Follows you · 5h  309   40  716      │
///   │ ━━━━━━━━━━━━━━ page strip ━━━━━━━━━━━━━━ │
///   └──────────────────────────────────────────┘
/// ```
///
/// - **One recognizer for the whole zone**, on the page's own view, over the
///   chrome and the sound's column alike: the items, and the gaps between them.
/// - **The taps and ♥'s hold keep what they do.** The slide begins past its
///   slop and then takes the touch from the item under it; ♥'s hold, once
///   begun, keeps the finger from the slide.
/// - **Only a clearly horizontal travel**: a vertical swipe pages the feed at
///   once.
/// - **Not the caption** (it had the slide from #2269 until the line came
///   between it and the strip), nor the screen's leading edge: both go back.
/// - A post without a strip (one photo, a text post): it never begins.
@MainActor
final class SnapFootSlide: NSObject, UIGestureRecognizerDelegate {
    let pan = UIPanGestureRecognizer()
    private weak var chrome: SnapChromeView?
    /// Whether the touch under way started in the zone.
    private(set) var isInZone = false

    init(chrome: SnapChromeView) {
        self.chrome = chrome
        super.init()
        pan.addTarget(self, action: #selector(slid))
        pan.delegate = self
    }

    /// The zone, in the chrome's space: from the top of what takes a touch on
    /// the line down to the foot of the strip's own area. Nil without a strip
    /// to drive.
    var zone: CGRect? {
        guard let chrome, chrome.alpha > 0.01, chrome.mediaPageBar.acceptsRelativeDrag,
              chrome.actionColumn.actionsOnAuthorLine else { return nil }
        let line = chrome.actionColumn.authorLine, strip = chrome.mediaPageBar
        let items = [line, chrome.soundStation] + (line.actions.map { Array($0.buttons.values) } ?? [])
        let top = items.map { $0.convert($0.bounds, to: chrome).minY }.min() ?? 0
        let foot = strip.convert(strip.bounds, to: chrome).midY + SnapMediaPageBarView.minimumTouchHeight / 2
        return CGRect(x: 0, y: top, width: chrome.bounds.width, height: max(0, foot - top))
    }

    /// Whether a slide that starts at `point`, in the chrome's space, is the
    /// strip's.
    func takes(_ point: CGPoint) -> Bool {
        guard let chrome, let zone, zone.contains(point) else { return false }
        let fromLeading = chrome.effectiveUserInterfaceLayoutDirection == .rightToLeft ? zone.maxX - point.x : point.x
        guard fromLeading > PagedScreenDismissalPolicy.edgeZone else { return false }
        // The items' reach goes up over the caption's last line: the words keep it.
        return chrome.captionLabel.isHidden || !chrome.captionLabel.frame.contains(point)
    }

    /// A travel (or velocity) clearly horizontal: x outweighs y by half again.
    static func isHorizontal(_ vector: CGPoint) -> Bool {
        abs(vector.x) > 0 && abs(vector.x) > abs(vector.y) * 1.5
    }

    // MARK: - The gesture

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        receives(at: touch.location(in: chrome))
    }

    /// A touch went down at `point`: where a drag began, past its slop, is no
    /// longer where the finger is.
    func receives(at point: CGPoint) -> Bool {
        isInZone = takes(point)
        return isInZone
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Past its slop, the travel says the direction; the velocity backs it
        // when the travel is still too small to read.
        let travel = pan.translation(in: pan.view)
        return mayBegin(travel == .zero ? pan.velocity(in: pan.view) : travel)
    }

    /// Whether the touch under way, heading the way `vector` says, is the strip's.
    func mayBegin(_ vector: CGPoint) -> Bool {
        isInZone && zone != nil && Self.isHorizontal(vector)
    }

    @objc private func slid() {
        chrome?.mediaPageBar.relativeDrag(pan.state, travel: pan.translation(in: chrome).x)
    }
}

/// A horizontal pager above the page asks the views under a drag whose it is.
extension SnapFeedCell: HorizontalDragClaiming {
    func claimsHorizontalDrag(velocity: CGPoint) -> Bool { chrome.footSlide.mayBegin(velocity) }
}

extension SnapFeedViewController {
    /// Whether a drag that began at `point` of `view` is the strip's of the post
    /// in front: UIKit's own back swipe, on a post opened by a plain push, asks.
    func footSlideTakes(_ point: CGPoint, in view: UIView) -> Bool {
        guard let chrome = activeSnapCell?.chrome else { return false }
        return chrome.footSlide.takes(chrome.convert(point, from: view))
    }
}
