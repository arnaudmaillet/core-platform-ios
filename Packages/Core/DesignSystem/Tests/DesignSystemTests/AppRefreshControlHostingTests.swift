import Testing
import UIKit
@testable import DesignSystem

/// #2686: once a list is a navigation bar's tracked scroll view, UIKit hosts
/// its refresh control outside it, by the bar (measured on the inbox:
/// `UITableView`, nil, then a plain `UIView`). The control kept following its
/// superview and so followed nothing: no loader, and UIKit's own refresh held
/// the list open. It follows the list whose `refreshControl` it is, and stops
/// once the list gives it up.
@MainActor
struct AppRefreshControlHostingTests {
    @Test func theControlFollowsItsListWhereverUIKitHostsIt() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 2000)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let control = AppRefreshControl()
        list.refreshControl = control
        let top = list.adjustedContentInset.top

        // UIKit moves the control out of the list, by the bar.
        let barHost = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 120))
        window.addSubview(barHost)
        control.removeFromSuperview()
        barHost.addSubview(control)

        let before = control.debugListReadings
        list.contentOffset.y = -top - PullRefreshRule.threshold / 2
        list.contentOffset.y = -top
        #expect(control.debugListReadings == before + 2,
                "the list's offsets went unread once the control was hosted outside it")

        // The list gives the control up (the profile's pages hand the pull to
        // their header); UIKit may leave it where it was.
        list.refreshControl = nil
        if control.superview == nil { barHost.addSubview(control) }
        let given = control.debugListReadings
        list.contentOffset.y = -top - PullRefreshRule.threshold / 2
        list.contentOffset.y = -top
        #expect(control.debugListReadings == given, "a list that gave the control up was still followed")
    }
}
