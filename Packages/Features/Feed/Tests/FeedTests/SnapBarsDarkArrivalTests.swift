import Testing
import UIKit
@testable import Feed

/// A full-screen media post's bars are dark from the push's first frame
/// (#2655): the style the page lends reaches the bars' glass in the lend's
/// own turn, not at the bars' next layout.
@MainActor
struct SnapBarsDarkArrivalTests {

    /// ⚠️ AN OVERRIDE REACHES A SUBTREE AT ITS NEXT LAYOUT. Traced on the iOS
    /// 27.2 simulator: lent at `viewWillAppear`, the navigation bar's glass
    /// kept the presenter's light trait for 0.3–0.6 s of the present, until
    /// the bar's own item transition laid it out, so the map's `[🔔] [+ 🔍]`
    /// stayed light over the flying card and ‹ morphed out of them light.
    @Test func aMediaPageHandsItsStyleToTheBarsWithoutALayoutPass() {
        let stack = Stack()
        #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .light,
                "the fixture does not start light")

        stack.lender.applyChromeTheme(hasMedia: true)

        // No layout pass between the lend and the reads.
        #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .dark,
                "the navigation bar's glass waits for a layout to go dark")
        #expect(stack.nav.toolbar.traitCollection.userInterfaceStyle == .dark,
                "the toolbar waits for a layout to go dark")
    }

    /// A text page follows the device: nothing is pushed dark.
    @Test func aTextPageLeavesTheBarsTheDevicesStyle() {
        let stack = Stack()

        stack.lender.applyChromeTheme(hasMedia: false)

        #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .light)
        #expect(stack.nav.toolbar.traitCollection.userInterfaceStyle == .light)
    }

    // MARK: - Fixtures

    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let nav: UINavigationController
        let host = Host()
        let lender: SnapChromeThemeLender

        init() {
            window.overrideUserInterfaceStyle = .light
            nav = UINavigationController(rootViewController: UIViewController())
            nav.setToolbarHidden(false, animated: false)
            window.rootViewController = nav
            window.isHidden = false
            nav.pushViewController(host, animated: false)
            window.layoutIfNeeded()
            lender = SnapChromeThemeLender(host: host)
        }
    }

    /// The screen lending its page's style, at rest.
    private final class Host: UIViewController, SnapChromeThemeLenderHost {
        var canAnimateBarItems: Bool { false }
    }
}
