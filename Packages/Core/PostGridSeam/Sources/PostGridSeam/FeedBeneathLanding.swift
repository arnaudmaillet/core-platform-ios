import UIKit

/// A page a reader is pushed over and closes DOWN onto: the place page,
/// inserted under the cluster feed (#2381). The feed stages that close
/// before the page is on the stack, so it tells the page what it needs
/// through this seam, the concrete page living in a feature the feed cannot
/// import.
@MainActor
public protocol FeedBeneathLanding: AnyObject {
    /// The chrome the page will run under once it is uncovered, said before
    /// it is in a window (`HeroPageViewController.stagingChromeTop`).
    var stagingChromeTop: CGFloat? { get set }
}
