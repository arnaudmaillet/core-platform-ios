import CoreModels
import CoreNavigation
import CoreStorage
import PostGrid
import ProfileData
import Testing
import UIKit
import UploadInterface
@testable import DesignSystem
@testable import PostSurfaces
@testable import Profile

/// The viewer's own profile with no post on it invites them to make the first
/// one (#3115), through the map's "+".
@MainActor
struct FirstPostInvitationTests {
    private final class Entry: CreateEntry {
        var createRows: [UIMenuElement] = [UIAction(title: "Camera") { _ in }]
        private(set) var opened: [CreateDestination] = []
        var continueUnfinished: (@MainActor () -> Void)? { didSet { onChange?() } }
        private var onChange: (@MainActor () -> Void)?

        func open(_ destination: CreateDestination) { opened.append(destination) }
        func observeUnfinished(_ onChange: @escaping @MainActor () -> Void) -> AnyObject {
            self.onChange = onChange
            return self
        }
    }

    private final class Card: UIView, OutgoingPostsCard {
        var onHeightChange: (() -> Void)?
        var wanted: CGFloat = 0 { didSet { onHeightChange?() } }
        func height(forWidth width: CGFloat) -> CGFloat { wanted }
    }

    private let entry = Entry()
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))

    private func makePager(isOwn: Bool = true) -> ProfileGalleryPagerView {
        let pager = ProfileGalleryPagerView(
            tabs: [.format(.activity), .saved], presence: SectionPresenceStore(scope: StorageScope()),
            makePage: TestGridPages.pageMaker()
        )
        if isOwn { pager.firstPost = FirstPostInvitation(entry: { [entry] in entry }) }
        pager.frame = window.bounds
        window.addSubview(pager)
        window.isHidden = false
        window.layoutIfNeeded()
        return pager
    }

    private func gallery(_ posts: ProfileViewModel.GalleryPageState) -> ProfileViewModel.GallerySnapshot {
        ProfileViewModel.GallerySnapshot(activity: posts, media: posts)
    }

    private let empty = ProfileViewModel.GalleryPageState.empty(message: "Posts will appear here.")
    private let onePost = ProfileViewModel.GalleryPageState.content([
        GalleryPost(id: PostID("one"), kind: .text, isRepost: false, thumbnailURL: nil, caption: "hello", publishedAtMS: 1),
    ])

    private func status(_ pager: ProfileGalleryPagerView, _ tab: ProfileTab = .format(.activity)) throws -> EmptyStateView? {
        try #require(pager.builtPage(for: tab) as? PostGridPageView).debugStatus
    }

    @Test func anEmptyOwnProfileOffersThePlusMenu() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        pager.render(gallery(empty))

        let status = try #require(try status(pager))
        #expect(status.debugTitle == "Share your first post")
        #expect(status.debugActionTitle == "Create")
        #expect(status.debugActionMenu != nil, "Create opens no menu")
    }

    /// ⚠️ A button nobody can press: the page let every touch on its status
    /// through to the list behind it, Try Again included.
    @Test func theButtonTakesATouch() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        for state in [empty, .failed(message: "No network.")] {
            pager.render(gallery(state))
            window.layoutIfNeeded()
            let status = try #require(try status(pager))
            let button = try #require(status.subviews.flatMap(\.subviews).compactMap { $0 as? UIButton }.first)
            let centre = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: window)
            let hit = window.hitTest(centre, with: nil)
            #expect(hit?.isDescendant(of: button) == true, "\(String(describing: hit)) took the touch")
        }
    }

    @Test func theMediaGalleryGoesStraightToThePicker() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        pager.render(gallery(empty))
        let media = try #require(pager.firstPostStatus(for: .format(.media)))
        #expect(media.title == "Share your first post" && media.actionTitle == "Create")
        guard case .press(let press) = media.action else { return #expect(Bool(false), "not a plain button") }
        press()
        #expect(entry.opened == [.upload])
    }

    @Test func aPostLeftUnfinishedIsTakenUpInstead() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        pager.render(gallery(empty))
        var resumed = 0
        entry.continueUnfinished = { resumed += 1 }

        let status = try #require(try status(pager))
        #expect(status.debugActionTitle == "Continue your draft")
        #expect(status.debugActionMenu == nil)
        status.debugTapAction()
        #expect(resumed == 1)

        entry.continueUnfinished = nil
        #expect(status.debugActionTitle == "Create")
    }

    @Test func itLeavesWithTheFirstPost() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        pager.render(gallery(empty))
        #expect(try status(pager) != nil)
        pager.render(gallery(onePost))
        #expect(try status(pager) == nil)
        #expect(pager.firstPostStatus(for: .format(.media)) == nil)
    }

    /// The first post is being published: its card stands there already.
    @Test func itLeavesWhileThePostIsOnItsWay() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        let card = Card()
        pager.outgoingPosts = card
        pager.render(gallery(empty))
        #expect(try status(pager)?.debugActionTitle == "Create")

        card.wanted = 80
        #expect(try status(pager)?.debugActionTitle == nil)
        #expect(pager.firstPostStatus(for: .format(.media)) == nil)

        card.wanted = 0
        #expect(try status(pager)?.debugActionTitle == "Create", "the post was taken back")
    }

    @Test func itNeverShowsWhileThePageLoads() throws {
        let pager = makePager()
        defer { window.isHidden = true }
        pager.render(gallery(.loading))
        #expect(try status(pager) == nil)
        pager.render(gallery(.failed(message: "No network.")))
        #expect(try status(pager)?.debugActionTitle == "Try Again")
    }

    @Test func someoneElsesProfileAndTheOtherTabsKeepTheirWords() throws {
        let other = makePager(isOwn: false)
        defer { window.isHidden = true }
        other.render(gallery(empty))
        #expect(try status(other)?.debugTitle == "No Posts Yet")
        #expect(try status(other)?.debugActionTitle == nil)

        let own = makePager()
        own.render(gallery(empty))
        #expect(own.firstPostStatus(for: .saved) == nil)
    }
}
