import AuthInterface
import Connect
import CoreContracts
import CoreModels
import CoreNavigation
#if MOCK_BACKEND
import CoreNetworkingMocks
#endif
import CoreStorage
import DesignSystem
import Feed
import FeedInterface
import Foundation
import LaunchArguments
import Maps
import MediaCore
import MediaPlayback
import UIKit
import Wallet

// Wallet (#2375): the one wallet, its likes outbox, the sheet and the Shop, and
// the economy's sellers. Its properties are declared in `AppContainer.swift`,
// since an extension holds no stored property; they are built here.
extension AppContainer {
    func makeWalletStore() -> WalletStore {
        let store = WalletStore(scope: storageScope)
        // A member's likes are points committed through `wallet.Stake`
        // (#676): every stake lands in the outbox too, and the sender commits
        // it — 10 s after the last tap, on leaving the post, on going to the
        // background — retrying with the batch's key.
        store.likeOutbox = likeOutbox
        // The economy paused (#3095, #3096): the wallet is kept, never asked
        // — no server, so no read, no claim, no purchase leaves the app; a
        // stake left unsent stays in its outbox for the economy's return;
        // and no demo stake is planted, which would show as a like nobody
        // gave.
        guard Economy.isOn else { return store }
        // A member's balance and hourly claim are the server's (#1098):
        // wallet.v1 GetWallet / ClaimReward, read by `walletServerSync`.
        store.server = ServerWallet(
            walletClient: Wallet_V1_WalletServiceClient(client: authenticatedRPCClient),
            viewer: viewerSession
        )
        // A committed like taken back (#3084, `-reaction-toggle`): the
        // mock's take-back; the fleet has none yet (backend#1012), so there
        // a like stays once its undo window has closed.
        let takingBack = likeTakeBack
        store.takesBackCommittedLikes = takingBack != nil
        let sender = LikeOutboxSender(outbox: likeOutbox, wallet: store, staking: likeStaking, takingBack: takingBack)
        // A final failure is told (#1775): the shell says it over the screen
        // in front.
        sender.onLikesGivenBack = { [likesGivenBack] back in likesGivenBack.send(back.message) }
        sender.start()
        likeOutboxSender = sender
        // Mock mode has no settlement service, so the claim sheet's stake
        // list would open empty on every fresh install. A one-time demo plan
        // stakes on the first mock posts — some active, some settled.
        #if MOCK_BACKEND
        if environment == .mock {
            store.seedDemoStakesIfNeeded(targetIDs: mockBackend.dataset.posts.prefix(8).map(\.postID))
        }
        #endif
        return store
    }

    /// Whether a bar wears the balance: a member's (#1146), and only with the
    /// economy on (#3096). The ONE answer every screen's builder is handed,
    /// asked as each screen is built; false gives the badge's room back to
    /// the title or the author, as a guest's bars already do.
    var showsBalance: @MainActor () -> Bool {
        { [unowned self] in Economy.isOn && memberGate.isMember }
    }

    /// The wallet sheet for a balance badge; none while the economy is paused
    /// (#3096).
    var walletSheetMaker: (@MainActor () -> UIViewController)? {
        guard Economy.isOn else { return nil }
        return { [unowned self] in makeWalletSheet() }
    }

    /// Settings → Wallet and Purchases (#400); none while the economy is
    /// paused (#3096), and Settings then has no such row.
    var walletSectionMaker: (@MainActor () -> UIViewController)? {
        guard Economy.isOn else { return nil }
        return { [unowned self] in
            WalletScreens.history(wallet: walletStore, deviceCache: walletHistoryCache)
        }
    }

    @MainActor
    func startWalletServerSync() {
        guard Economy.isOn, walletServerSync == nil else { return }
        let sync = WalletServerSync(wallet: walletStore, scope: storageScope)
        sync.start()
        walletServerSync = sync
    }

    /// The wallet sheet every balance badge presents: the store, plus the
    /// Feed feature's post lookup so each stake row shows its post.
    ///
    /// ⚠️ A MEMBER'S ONLY (#1146): a guest has no badge, no Shop and no
    /// wallet, so no entry point may open it for one — a stray one would show
    /// an empty member wallet.
    func makeWalletSheet() -> UIViewController {
        assert(memberGate.isMember, "the wallet sheet was asked for a guest (#1146)")
        // One sheet with two heights (#1494): the daily glance, and the rest
        // of the wallet below it.
        return WalletScreens.sheet(
            wallet: walletStore,
            lookUpPosts: { [unowned self] ids in await self.feedFeature.galleryPosts(ids) },
            imagePipeline: imagePipeline,
            // A stake row opens its post the way a card on a profile
            // does — the same flight, owned by Feed.
            openFeedHero: { [unowned self] ids, presenter, origin in
                self.feedFeature.presentSnapFeedHero(postIDs: ids, from: presenter, origin: origin)
            },
            // "Find a post to stake": the feed, the sheet down.
            findPosts: { [unowned self] in self.router.route(to: .feed) },
            // The Shop door: Maps' storefront, with the account's countries,
            // the Boosts and the profile items. None without countries.
            makeShop: countryAccess.map { countries in
                { [unowned self] in
                    CountryShopViewController.storefront(
                        access: countries, stakePacks: self.stakePacks, profileItems: self.profileItems,
                        media: ShopMedia(images: self.imagePipeline, videos: self.videoPlayback)
                    )
                }
            },
            historyCache: walletHistoryCache,
            // "How it works", once per account: who is here (#2376).
            owner: { [storageScope] in storageScope.owner }
        )
    }

    /// The Shop opened on its Boosts — where the stake menu's "Get ×100
    /// cartridges in the Shop" goes, from the feed rail, the composer and
    /// every card (`ShellTabBarController`, `StakeShopOpening`). The SAME
    /// screen the Wallet's gems card and the map's header push, with the
    /// same sellers; nil where they sell nothing (no shop door either).
    func makeStakeShopScreen() -> UIViewController? {
        guard Economy.isOn, let countryAccess, let stakePacks else { return nil }
        return CountryShopViewController.storefront(
            access: countryAccess, stakePacks: stakePacks, profileItems: profileItems,
            focus: .boosts,
            media: ShopMedia(images: imagePipeline, videos: videoPlayback)
        )
    }

    /// Says a stake the server did not spend (#1775), on whatever is in front
    /// in `window`, for as long as the caller holds what this returns.
    func makeStakeRefundNotices(in window: UIWindow) -> AnyObject {
        StakeRefundNotifier(wallet: walletStore, window: window)
    }

    /// A balance badge: `apply` installs each bar item it hands over, and the
    /// badge lasts as long as the caller holds what this returns. Its tap
    /// presents `makeWalletSheet()` from `presenter`. No root header wears
    /// one since #2475 (the profiles left the list, revising #2336); the
    /// Profile tab keeps one unshown in DEBUG for `-open-wallet`.
    func makeWalletBadge(
        presenter: UIViewController?, apply: @escaping (UIBarButtonItem) -> Void
    ) -> AnyObject {
        let installer = WalletBadgeInstaller(
            wallet: walletStore,
            presenter: presenter,
            makeSheet: { [unowned self] in self.makeWalletSheet() },
            apply: apply
        )
        #if DEBUG
        // `-open-wallet` (QA, `WalletSheetUITests`): the Profile tab's
        // unshown badge answers the hook (#2475). It presents only once its
        // presenter is in the window: pair `-open-wallet` with `-select-tab 2`.
        // Nothing to open while the economy is paused (#3096).
        if Economy.isOn { installer.presentSheetIfAskedAtLaunch() }
        #endif
        return installer
    }

    /// Where a committed like is taken back (#3084): the mock backend's, in
    /// mock mode; none on the fleet until wallet.v1 has one (backend#1012).
    var likeTakeBack: (any LikeTakingBack)? {
        #if MOCK_BACKEND
        return makeMockLikeTakeBack()
        #else
        return nil
        #endif
    }

    func makeLikeStaking() -> WalletLikeStaking {
        WalletLikeStaking(
            walletClient: Wallet_V1_WalletServiceClient(client: authenticatedRPCClient),
            viewer: viewerSession
        )
    }

    func makeProfileItems() -> ProfileItemService? {
        #if MOCK_BACKEND
        // Nothing is sold while the economy is paused (#3096); what a profile
        // already wears is on the profile, and stays drawn.
        guard Economy.isOn, environment == .mock else { return nil }
        return ProfileItemService(
            accountID: MockAuthService.accountID,
            wallet: walletStore,
            store: ProfileItemStore(),
            teen: teenProtections,
            isMember: { [unowned self] in self.memberGate.isMember }
        )
        #else
        return nil
        #endif
    }

    func makeStakePacks() -> StakePackService? {
        guard Economy.isOn, environment.isMock else { return nil }
        return StakePackService(wallet: walletStore)
    }
}
