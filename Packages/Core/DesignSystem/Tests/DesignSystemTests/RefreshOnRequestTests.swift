import Testing
import UIKit
@testable import DesignSystem

/// A refresh asked for without the pull (#2842, the owner's decision 8:
/// VoiceOver's "Refresh"): the same refresh as a finger's, once at a time,
/// and the control a pager's shown page wears, found from the page.
@MainActor
struct RefreshOnRequestTests {
    @Test func aListsControlRefreshesOnRequestOnceAtATime() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 2000)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let control = AppRefreshControl()
        control.minimumShown = 0
        var refreshes = 0
        control.onRefresh = { refreshes += 1 }
        list.refreshControl = control
        #expect(control.refreshOnRequest())
        #expect(control.isRefreshing)
        #expect(refreshes == 1, "the host hears it as it hears a pull")
        #expect(!control.refreshOnRequest(), "one at a time")
        #expect(refreshes == 1)
        control.endRefreshing()
        #expect(!control.isRefreshing)
    }

    @Test func thePagesControlIsFoundUnderItsView() {
        let page = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let wrapper = UIView(frame: page.bounds)
        page.addSubview(wrapper)
        #expect(AppRefreshControl.first(in: page) == nil)
        let list = UITableView(frame: page.bounds)
        wrapper.addSubview(list)
        #expect(AppRefreshControl.first(in: page) == nil, "a list with no control")
        let control = AppRefreshControl()
        list.refreshControl = control
        #expect(AppRefreshControl.first(in: page) === control)
    }

    @Test func theHeroIndicatorRefreshesOnRequestOnceAtATime() {
        let indicator = HeroPullToRefreshView()
        indicator.minimumShown = 0
        var refreshes = 0
        indicator.onRefresh = { refreshes += 1 }
        #expect(indicator.refreshOnRequest())
        #expect(indicator.debugIsRefreshing)
        #expect(!indicator.refreshOnRequest())
        #expect(refreshes == 1)
    }
}
