import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// The boost controls' spend contract — the same on both surfaces that carry
/// one (the rail anchor on media pages, the comments composer's trailing
/// button): a tap asks for the DEFAULT amount, the long-press menu offers the
/// default and the ×100 shot (live only with a pack loaded; without one, the
/// way to the Shop), and neither
/// control decides affordability (that verdict is the wallet-holding host's,
/// delivered back as feedback).
@MainActor
struct BoostControlTests {

    /// The user's call (2026-10-02): one point a tap. Every surface below
    /// reads it from the one constant.
    @Test func theDefaultStakeIsOnePoint() {
        #expect(WalletStore.Policy.defaultStakeAmount == 1)
        #expect(WalletStore.Policy.StakePack.likesPerShot == 100)
    }

    // MARK: - Rail anchor

    @Test func railBoostTapAsksForTheDefaultAmount() {
        let button = SnapRailBoostButton()
        var received: [WalletStakeSpend] = []
        button.onBoost = { received.append($0) }

        button.sendActions(for: .primaryActionTriggered)

        #expect(received == [.likes(WalletStore.Policy.defaultStakeAmount)])
    }

    /// No pack, no Shop above: the menu offers the default amount and a
    /// disabled ×100 that points to the Shop — no Max, no free 100. Through
    /// the builder, not `menu.children`: the menu is a deferred element
    /// resolved only at present time.
    @Test func railMenuWithoutAPackOffersOnlyTheDefault() {
        let button = SnapRailBoostButton()
        button.setWalletContext(balance: 200, undoableAmount: 0)
        let actions = button.currentMenuActions().compactMap { $0 as? UIAction }
        #expect(actions.map(\.title) == ["×100", StakeMenu.likes(WalletStore.Policy.defaultStakeAmount)])
        #expect(actions[0].subtitle == "Get ×100 cartridges in the Shop")
        #expect(actions[0].attributes.contains(.disabled))
        #expect(actions[1].attributes.contains(.disabled) == false)
    }

    /// No pack, under a screen that opens the Shop (the shell, up the
    /// responder chain): the ×100 row is enabled and asks THAT opener for the
    /// Shop — it stakes nothing.
    @Test func railMenuWithoutAPackOpensTheShop() throws {
        let screen = ShopOpenerSpy()
        let button = SnapRailBoostButton()
        screen.view.addSubview(button)
        var received: [WalletStakeSpend] = []
        button.onBoost = { received.append($0) }
        button.setWalletContext(balance: 200, undoableAmount: 0)

        let row = try #require(button.currentMenuActions().first as? UIAction)
        #expect(row.title == "×100")
        #expect(row.attributes.contains(.disabled) == false)
        row.performWithSender(nil, target: nil)

        #expect(screen.asked == 1)
        #expect(received.isEmpty)
    }

    /// Short of a shot's 100 points, or of room for them on the post, the
    /// loaded shot is refused — and says which.
    @Test func railShotNeedsAHundredPointsAndRoomForThem() throws {
        let button = SnapRailBoostButton()
        button.setWalletContext(balance: 99, undoableAmount: 0, stakeShots: 2)
        let broke = try #require(button.currentMenuActions().first as? UIAction)
        #expect(broke.attributes.contains(.disabled))
        #expect(broke.subtitle == "Not enough likes")

        button.setSpentTotal(200)
        button.setWalletContext(balance: 250, undoableAmount: 0, stakeShots: 2)
        // Under the "You staked" line the snap feed's menu now opens with.
        let full = try #require(
            button.currentMenuActions().compactMap { $0 as? UIAction }.first { $0.title.hasPrefix("×100") }
        )
        #expect(full.attributes.contains(.disabled))
        #expect(full.subtitle == "Only 50 likes more fit on this post")
    }

    /// A loaded pack: "×100 — N left", and picking it asks for a SHOT.
    @Test func railMenuWithAPackAsksForAShot() throws {
        let button = SnapRailBoostButton()
        var received: [WalletStakeSpend] = []
        button.onBoost = { received.append($0) }
        button.setWalletContext(balance: 200, undoableAmount: 0, stakeShots: 2)

        let shot = try #require(button.currentMenuActions().first as? UIAction)
        #expect(shot.title == "×100 — 2 left")
        #expect(shot.subtitle == "100 likes in one tap")
        shot.performWithSender(nil, target: nil)
        #expect(received == [.shot])
    }

    /// A full post disables every amount but Undo in the menu, and the pill
    /// itself stays live (#2554): the wallet refuses the tap, with the shake.
    @Test func aFullPostRefusesEverythingButUndo() {
        let button = SnapRailBoostButton()
        button.setSpentTotal(WalletStore.Policy.perTargetBoostCap)
        button.setWalletContext(balance: 500, undoableAmount: 0, stakeShots: 5)
        #expect(button.isEnabled)

        button.setWalletContext(balance: 500, undoableAmount: 30, stakeShots: 5)
        #expect(button.isEnabled)
        let actions = button.currentMenuActions().compactMap { $0 as? UIAction }
        #expect(actions.dropLast().allSatisfy { $0.attributes.contains(.disabled) })
        #expect(actions.last?.title == "Undo stakes (30)")
    }

    // MARK: - Affordability & session undo

    /// An empty wallet leaves the pill live, as a card's chip is (#2554): a
    /// tap still asks for the default amount (the wallet refuses it, with the
    /// shake), and the menu still offers the way to the Shop. A disabled
    /// button delivers no long press, so disabling it hid the Shop.
    @Test func railAnchorStaysLiveOnAnEmptyWalletAndKeepsTheShop() throws {
        let screen = ShopOpenerSpy()
        let button = SnapRailBoostButton()
        screen.view.addSubview(button)
        var received: [WalletStakeSpend] = []
        button.onBoost = { received.append($0) }
        button.setWalletContext(balance: 0, undoableAmount: 0, stakeShots: 0)

        #expect(button.isEnabled)
        button.sendActions(for: .primaryActionTriggered)
        #expect(received == [.likes(WalletStore.Policy.defaultStakeAmount)])

        let shop = try #require(button.currentMenuActions().first as? UIAction)
        #expect(shop.attributes.contains(.disabled) == false)
        shop.performWithSender(nil, target: nil)
        #expect(screen.asked == 1)
    }

    /// The Undo entry exists exactly while a session spend is takeable, and
    /// fires the undo callback.
    @Test func railMenuOffersUndoOnlyWhileTakeable() throws {
        let button = SnapRailBoostButton()
        button.setWalletContext(balance: 60, undoableAmount: 20)
        var undone = false
        button.onUndo = { undone = true }

        let actions = button.currentMenuActions().compactMap { $0 as? UIAction }
        #expect(actions.count == 3)
        let undo = try #require(actions.first { $0.title == "Undo stakes (20)" })
        undo.performWithSender(nil, target: nil)
        #expect(undone)

        // Nothing undoable → no entry.
        button.setWalletContext(balance: 60, undoableAmount: 0)
        #expect(button.currentMenuActions().count == 2)
    }

    @Test func composerBoostSharesTheSameContextContract() throws {
        let bar = CommentsInputBar()
        let boost = try #require(
            bar.subviews.compactMap { $0 as? UIButton }
                .first { $0.accessibilityLabel == "Boost post" }
        )
        // Live on an empty wallet, as the rail's pill and a card's chip are
        // (#2554).
        bar.setBoostContext(balance: 0, undoableAmount: 0)
        #expect(boost.isEnabled)
        bar.setBoostContext(balance: 0, undoableAmount: 50)
        #expect(boost.isEnabled)

        var undone = false
        bar.onBoostUndo = { undone = true }
        let actions = bar.currentBoostMenuActions().compactMap { $0 as? UIAction }
        let undo = try #require(actions.first { $0.title == "Undo stakes (50)" })
        undo.performWithSender(nil, target: nil)
        #expect(undone)
    }

    /// The composer's menu is the rail's: the shot, live with a pack.
    @Test func composerMenuWithAPackAsksForAShot() throws {
        let bar = CommentsInputBar()
        var received: [WalletStakeSpend] = []
        bar.onBoost = { received.append($0) }
        bar.setBoostContext(balance: 200, undoableAmount: 0, stakeShots: 2)

        let shot = try #require(bar.currentBoostMenuActions().first as? UIAction)
        #expect(shot.title == "×100 — 2 left")
        shot.performWithSender(nil, target: nil)
        #expect(received == [.shot])
    }

    /// The composer's empty-pack row opens the Shop, as the rail's does.
    @Test func composerMenuWithoutAPackOpensTheShop() throws {
        let screen = ShopOpenerSpy()
        let bar = CommentsInputBar()
        screen.view.addSubview(bar)
        var received: [WalletStakeSpend] = []
        bar.onBoost = { received.append($0) }
        bar.setBoostContext(balance: 200, undoableAmount: 0)

        let row = try #require(bar.currentBoostMenuActions().first as? UIAction)
        #expect(row.title == "×100")
        #expect(row.attributes.contains(.disabled) == false)
        row.performWithSender(nil, target: nil)

        #expect(screen.asked == 1)
        #expect(received.isEmpty)
    }

    // MARK: - Comments composer

    @Test func composerBoostTapAsksForTheDefaultAmount() throws {
        let bar = CommentsInputBar()
        var received: [WalletStakeSpend] = []
        bar.onBoost = { received.append($0) }

        let boost = try #require(
            bar.subviews.compactMap { $0 as? UIButton }
                .first { $0.accessibilityLabel == "Boost post" }
        )
        boost.sendActions(for: .primaryActionTriggered)

        #expect(received == [.likes(WalletStore.Policy.defaultStakeAmount)])
    }

    /// The bubble wears the like's glyph; its long press raises no menu
    /// since #3076 (the builder stays for the parked review: the ×100 shot
    /// and the default).
    @Test func composerBoostCarriesTheTrendingGlyphAndNoMenu() throws {
        let bar = CommentsInputBar()
        let boost = try #require(
            bar.subviews.compactMap { $0 as? UIButton }
                .first { $0.accessibilityLabel == "Boost post" }
        )
        // The star face, not the "+" this slot used to wear.
        #expect(boost.configuration?.image != nil)
        #expect(boost.menu == nil, "the bubble's long press still raises the stake menu")
        #expect(bar.currentBoostMenuActions().count == 2)
        #expect(boost.showsMenuAsPrimaryAction == false)
    }

    // MARK: - The like face (#668)

    private static let railGlyph = SnapActionColumn.heartConfiguration

    private static func drawn(_ image: UIImage?) -> Data? { image?.pngData() }

    /// A heart either way: an OUTLINE in the page's ink while the viewer has
    /// staked nothing, the Points heart once they have — the button's OWN
    /// image, no overlay laid on the glass (#1182) — never a number in its
    /// place (#680).
    @Test func railHeartIsAnInkOutlineAtRestTheLikesHeartOnceStakedNeverANumber() {
        let white = Self.drawn(LikesSymbol.likeImage(staked: false, Self.railGlyph))

        let button = SnapRailBoostButton()
        #expect(Self.drawn(button.configuration?.image) == white)
        #expect(button.configuration?.image?.renderingMode == .alwaysTemplate, "the resting heart takes the ink")
        // The content's ink, which the column's style resolves (#695).
        #expect(button.configuration?.baseForegroundColor == .label)
        #expect(button.configuration?.attributedTitle == nil)

        button.setSpentTotal(60)
        #expect(Self.drawn(button.configuration?.image) == Self.drawn(LikesSymbol.likeImage(staked: true, Self.railGlyph)),
                "the staked heart is the button's own filled glyph")
        #expect(button.configuration?.image?.renderingMode == .alwaysOriginal, "the staked heart carries its own colour")
        #expect(!button.subviews.contains { $0 is LikesHeartView }, "a heart laid over the glass")
        #expect(button.configuration?.attributedTitle == nil, "the spend came back as a number")

        button.setSpentTotal(0)
        #expect(Self.drawn(button.configuration?.image) == white)
    }

    /// A like moves the pill by the glass's own press only: the spend's
    /// receipt adds no dip of its own (#1186 — it read as a tremble).
    @MainActor @Test func theReceiptLeavesThePillUnscaled() {
        let chrome = SnapChromeView()
        chrome.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        chrome.layoutIfNeeded()
        chrome.boostReceipts.spend(1)
        #expect(chrome.debugBoostButtonTransform == .identity)
    }

    /// VoiceOver reads the like state and both counts.
    @Test func railReadsTheLikeAndBothCounts() {
        let button = SnapRailBoostButton()
        #expect(button.accessibilityLabel == "Like")
        button.setLikeCount(1_203)
        #expect(button.accessibilityValue == "1.2K likes")
        button.setSpentTotal(3)
        #expect(button.accessibilityValue == "1.2K likes, you staked 3 likes")
        button.setLikeCount(nil)
        #expect(button.accessibilityValue == "you staked 3 likes", "a hidden count is not read")
    }

    /// The snap feed's menu says what the viewer has staked, above zero only.
    @Test func railMenuSaysTheStakeAboveZeroOnly() throws {
        let button = SnapRailBoostButton()
        button.setWalletContext(balance: 200, undoableAmount: 0)
        #expect(button.currentMenuActions().compactMap { $0 as? UIAction }
            .allSatisfy { !$0.title.hasPrefix("You staked") })

        button.setSpentTotal(37)
        let first = try #require(button.currentMenuActions().first as? UIAction)
        #expect(first.title == "You staked 37 likes")
        #expect(first.attributes.contains(.disabled), "a line that reads, not one that acts")
    }

    /// ...and the cards' like-chip menu, `StakeMenu`'s default, does not.
    @Test func theCardsMenuNeverSaysTheStake() {
        let state = StakeMenu.State(
            balance: 200, stakedOnTarget: 37, undoable: 0, perTargetCap: 250,
            tapAmount: 1, shotsLeft: 0, shotAmount: 100
        )
        let titles = StakeMenu.elements(for: state, stake: { _ in }, shoot: {}, undo: nil)
            .compactMap { ($0 as? UIAction)?.title }
        #expect(!titles.contains { $0.hasPrefix("You staked") })
    }

    // MARK: - The like badge (#668)

    private static func chrome(likes: Int64, media: Bool = true) -> SnapChromeView {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("post-1"), authorID: ProfileID("profile-1"), authorName: "Ana",
            metaText: "@ana", avatarURL: nil, caption: "A caption",
            mediaURL: media ? URL(string: "mock://media/1") : nil, mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: likes
        ))
        chrome.layoutIfNeeded()
        return chrome
    }

    /// The post's live count, the viewer's stake already in it (#896): the
    /// stake itself only inks the heart — adding it here counted a committed
    /// stake twice — and the count moves when the store's does.
    @Test func theBadgeIsThePostsLiveCountAndTheStakeOnlyInksTheHeart() {
        let chrome = Self.chrome(likes: 40)
        #expect(chrome.debugLikeBadgeText == "40")
        chrome.setBoostTotal(2, animated: true)
        #expect(chrome.debugLikeBadgeText == "40", "the stake reaches the count through the store, once")
        chrome.setPostLikeCount(42)
        #expect(chrome.debugLikeBadgeText == "42")
        chrome.setBoostTotal(0, animated: true)
        chrome.setPostLikeCount(40)
        #expect(chrome.debugLikeBadgeText == "40")
        // The app's one compact spelling.
        #expect(Self.chrome(likes: 1_203).debugLikeBadgeText == "1.2K")
    }

    /// A post nobody liked yet reads "0" (#680); the viewer's like takes it
    /// to one, an Undo back to zero.
    @Test func zeroLikesReadZero() {
        let chrome = Self.chrome(likes: 0)
        #expect(chrome.debugLikeBadgeText == "0")
        chrome.setPostLikeCount(1)
        #expect(chrome.debugLikeBadgeText == "1")
        chrome.setPostLikeCount(0)
        #expect(chrome.debugLikeBadgeText == "0")
    }

    /// ⚠️ THE COUNT IS THE PILL'S OWN (#692): its title, under the heart —
    /// not a label laid over the glass, which read as pasted on.
    @Test func theCountIsThePillsOwnTitle() throws {
        let chrome = Self.chrome(likes: 0)
        let pill = chrome.debugBoostButton
        #expect(pill.configuration?.title == "0")
        #expect(pill.configuration?.image != nil, "the count took the heart's place")
        #expect(pill.configuration?.imagePlacement == .top)
        #expect(chrome.debugLikeBadgeFrame.minY > chrome.debugLikeHeartFrame.maxY, "the count is not under the heart")
        #expect(chrome.debugBoostButton.titleLabel?.isDescendant(of: chrome.debugBoostButton) == true)

        chrome.setPostLikeCount(1)
        #expect(pill.configuration?.title == "1")
    }

    /// The like button is on every page (#1713: no post hides its likes),
    /// its count following the live one; a text page wears the page's pill
    /// like any other (#695).
    @Test func theLikeButtonIsOnEveryPage() {
        let media = Self.chrome(likes: 900)
        media.setBoostTotal(3)
        media.setPostLikeCount(903)
        #expect(!media.debugBoostButton.isHidden, "a post lost its like button")
        #expect(media.debugLikeBadgeText == "903")

        let text = Self.chrome(likes: 900, media: false)
        #expect(text.debugLikeBadgeText == "900")
    }

    /// The comments panel's stake bubble wears the same face, badge and menu
    /// line — so the layouts' crossfade stays between two identical bubbles.
    @Test func theComposersLikeFaceMatchesTheRails() throws {
        let bar = CommentsInputBar()
        bar.usesLikeFace = true
        let boost = try #require(
            bar.subviews.compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "Like" }
        )
        bar.setLikeCount(40)
        #expect(bar.debugLikeBadgeText == "40")
        #expect(boost.configuration?.image != nil)
        // At rest an outline in the PAGE's ink — the panel and a text page
        // are not drawn over media (#680).
        #expect(boost.configuration?.image?.renderingMode == .alwaysTemplate)
        #expect(boost.configuration?.baseForegroundColor == .label)

        // The stake inks the heart; the count arrives from the store with
        // the stake in it (#896).
        bar.setBoostTotal(2, animated: true)
        bar.setLikeCount(42)
        #expect(bar.debugLikeBadgeText == "42")
        #expect(boost.configuration?.image != nil)
        #expect(boost.configuration?.title == "42", "the composer's pill does not carry its count")
        #expect(boost.accessibilityValue == "42 likes, you staked 2 likes")
        let first = try #require(bar.currentBoostMenuActions().first as? UIAction)
        #expect(first.title == "You staked 2 likes")
    }

    /// Off (post detail, everywhere but the snap panel): the receipt face as
    /// before, and no badge.
    @Test func withoutTheLikeFaceTheComposerKeepsItsReceipt() {
        let bar = CommentsInputBar()
        bar.setLikeCount(40)
        bar.setBoostTotal(60)
        #expect(bar.debugLikeBadgeText == nil)
        let titles = bar.currentBoostMenuActions().compactMap { ($0 as? UIAction)?.title }
        #expect(!titles.contains { $0.hasPrefix("You staked") })
    }

    @Test func composerBoostSwapsGlyphForSpentTotalAndBack() throws {
        let bar = CommentsInputBar()
        let boost = try #require(
            bar.subviews.compactMap { $0 as? UIButton }
                .first { $0.accessibilityLabel == "Boost post" }
        )
        bar.setBoostTotal(60)
        #expect(boost.configuration?.image == nil)
        #expect((boost.configuration?.attributedTitle).map { String($0.characters) } == "60")

        bar.setBoostTotal(0)
        #expect(boost.configuration?.image != nil)
        #expect(boost.configuration?.attributedTitle == nil)
    }

    // MARK: - The feed header's balance badge

    /// With a wallet injected the trailing run is the badge alone at rest —
    /// the author pill is the toolbar's (#671) — and it stays the badge alone
    /// while a text post's thread holds the page. (A media post's comments
    /// are a sheet, #2087: the page's bar wears no ✕ any more.)
    @Test func feedTrailingRunEndsWithTheWalletBadgeWhenAWalletIsWired() throws {
        let (feed, _) = Self.walletFeed()

        let resting = feed.navigationItem.rightBarButtonItems ?? []
        #expect(resting.count == 1)
        #expect(resting.first?.customView is WalletBadgeButton)

        feed.setEngagedChrome(true, hasMedia: false, animated: false)
        let engaged = feed.navigationItem.rightBarButtonItems ?? []
        #expect(engaged.count == 1)
        #expect(engaged.first == resting.first)

        feed.setEngagedChrome(false, hasMedia: false, animated: false)
        #expect((feed.navigationItem.rightBarButtonItems ?? []).count == 1)
        #expect((feed.navigationItem.leftBarButtonItems ?? []).isEmpty, "a tab root has no way back")
    }

    /// A pushed feed keeps its back arrow at the edge while a thread holds
    /// the page: a text post's thread IS the page, and a media post's is a
    /// sheet (#2087).
    @Test func thePushedFeedKeepsItsArrowWhileEngaged() throws {
        let (feed, _) = Self.walletFeed()
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        feed.beginAppearanceTransition(true, animated: false)
        feed.endAppearanceTransition()
        let arrow = try #require(feed.debugBackItem)
        #expect(feed.navigationItem.leftBarButtonItems?.first === arrow)

        feed.setEngagedChrome(true, hasMedia: false, animated: false)
        #expect(feed.navigationItem.leftBarButtonItems?.first === arrow)

        feed.setEngagedChrome(false, hasMedia: false, animated: false)
        #expect(feed.navigationItem.leftBarButtonItems?.first === arrow)
    }

    /// No wallet → an empty trailing run at rest: the author pill is the
    /// toolbar's.
    @Test func feedTrailingRunIsEmptyWithoutAWallet() {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: InertFeedProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        // The classic screen: these hold its bars (#2651 made the new layout the default).
        feed.layout = .classic
        feed.loadViewIfNeeded()
        #expect((feed.navigationItem.rightBarButtonItems ?? []).isEmpty)
    }

    /// The header badge renders the live balance and re-renders on a spend —
    /// the store's scoped change post, heard by the same screen that spent.
    @Test func feedHeaderBadgeTracksTheBalance() throws {
        let (feed, wallet) = Self.walletFeed()
        let badge = try #require(
            (feed.navigationItem.rightBarButtonItems ?? [])
                .compactMap { $0.customView as? WalletBadgeButton }.first
        )
        #expect(badge.renderedCount == wallet.balance.formattedCompact())

        wallet.boost(targetID: "post-x", amount: 10)
        // The observer hops through OperationQueue.main; drain it.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(badge.renderedCount == wallet.balance.formattedCompact())
    }

    // MARK: - Helpers

    /// A guest's post wears no balance (#1146), nor anyone's while the economy
    /// is paused (#3096): the wallet still backs the rail's like, but the bar
    /// has no badge.
    @Test func aGuestsFeedHasNoBalanceBadge() {
        let (feed, _) = Self.walletFeed(showsBalance: false)
        let items = (feed.navigationItem.rightBarButtonItems ?? []) + (feed.navigationItem.leftBarButtonItems ?? [])
        #expect(!items.contains { $0.customView is WalletBadgeButton }, "a guest's post shows the balance")
    }

    private static func walletFeed(showsBalance: Bool = true) -> (SnapFeedViewController, WalletStore) {
        let suite = "boost-control-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let wallet = WalletStore(defaults: defaults, scope: StorageScope())
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: InertFeedProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            wallet: wallet,
            showsBalance: showsBalance,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        // The classic screen: these hold its bars (#2651 made the new layout the default).
        feed.layout = .classic
        feed.loadViewIfNeeded()
        return (feed, wallet)
    }
}

/// The empty provider, restated: the presentation suite's own is file-private
/// (test files don't share private helpers), and these tests need nothing
/// more than a feed that renders zero pages.
private final class InertFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(
                id: id, authorID: ProfileID("p"), caption: "hi",
                attachments: [], publishedAt: Date(timeIntervalSince1970: 0)
            ),
            author: AuthorSummary(
                id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil
            ),
            likeCount: 0
        )
    }
}

/// A screen that can open the Shop — counts the asks, builds nothing (a
/// presentation never completes in the test host; DesignSystem's
/// `StakeShopTests` covers presenting).
@MainActor
private final class ShopOpenerSpy: UIViewController, StakeShopOpening {
    var asked = 0
    func makeStakeShop() -> UIViewController? {
        asked += 1
        return nil
    }
}
