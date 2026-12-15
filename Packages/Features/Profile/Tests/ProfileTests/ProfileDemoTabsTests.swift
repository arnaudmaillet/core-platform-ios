import Testing
@testable import Profile

/// The `-profile-many-tabs` switch (#2694; twelve pages since #2953): demo
/// pages after the real ones, shown empty, so the owner sees the selector
/// with many tabs.
@MainActor
struct ProfileDemoTabsTests {
    @Test func theSwitchAddsTwelveNumberedDemoTabs() {
        #expect(ProfileTab.demoTabs(on: true).map(\.title) == (1...12).map { "Demo \($0)" })
        #expect(ProfileTab.demoTabs(on: false).isEmpty)
    }

    @Test func aDemoTabShowsEmptyAndStaysAListWithoutPaging() {
        let demo = ProfileTab.demo(3)
        let snapshot = ProfileViewModel.GallerySnapshot(activity: .empty(message: ""), media: .empty(message: ""))
        #expect(ProfileTabPages.shownTabs([.format(.activity), demo], in: snapshot, isOwnProfile: false) == [demo])
        #expect(ProfileGalleryPagerView.style(for: demo) == .list)
        #expect(demo.format == nil && demo.emptyState.title == "Demo 3")
    }
}
