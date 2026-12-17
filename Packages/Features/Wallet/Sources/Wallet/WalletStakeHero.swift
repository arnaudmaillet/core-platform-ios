import CoreModels
import CoreNavigation
import DesignSystem
import FeedInterface
import PostGrid
import Transitions
import UIKit

/// How a stake row opens its post (#1476, #1477) — the Wallet sheet's preview and the
/// Stakes screen alike: the feed flies out of the row the way a card on a
/// profile opens, the thumbnail for a media post, the row's own twin for a
/// text post (#2988), through the same hero.
@MainActor
enum WalletStakeHero {
    /// The feed's window, from the tapped stake down.
    static let feedWindow = 20

    /// Opens the feed on `order` from `id` on, over `presenter`.
    ///
    /// ⚠️ **OVER THE SHEET, NOT INSIDE IT.** The feed flies with a navigation
    /// push, and a sheet's own stack would keep the feed in the sheet's
    /// shape. So a clear, full-screen stack is presented over the sheet
    /// without animation (`OverSheetFeedHost`), the feed is pushed onto IT,
    /// and the flight measures the row through the clear host — the sheet
    /// stays visible underneath for the whole trip. The host dismisses
    /// itself, unanimated, once the feed has flown home.
    ///
    /// The window is the list's own order from the tapped row down, so the
    /// feed pages through the stakes exactly as the list shows them; and a
    /// dismissal lands on the row that opened it, whatever the viewer paged
    /// to — the product rule of every ranked list in the app — crossfading
    /// when the page it closes is another post's.
    static func open(
        stake id: String, order: [String], posts: [PostID: GalleryPost], from presenter: UIViewController,
        list: UICollectionView, cell: @escaping (String) -> WalletStakeCell?,
        twin: @escaping (String) -> WalletStakeCell?,
        openFeedHero: @escaping WalletSheetViewController.OpenFeedHero
    ) {
        guard presenter.presentedViewController == nil, let post = posts[PostID(id)],
              let start = order.firstIndex(of: id) else { return }
        let stream = Array(order[start...].compactMap { posts[PostID($0)] }.prefix(feedWindow))
        let flight = heroOrigin(for: post, stream: stream, list: list, cell: { cell(id) }, twin: { twin(id) })
        OverSheetFeedHost.present(over: presenter) { host in
            openFeedHero(stream.map(\.id), host, flight)
        }
    }

    /// The row's thumbnail (media) or card (text), in `space` — nil once it
    /// has scrolled out of the list's visible part.
    private static func frame(
        of cell: WalletStakeCell?, card: Bool, list: UICollectionView, in space: UICoordinateSpace
    ) -> CGRect? {
        guard let cell else { return nil }
        let inList = cell.convert(cell.bounds, to: list)
        guard list.bounds.intersects(inList) else { return nil }
        return card ? cell.convert(cell.bounds, to: space) : cell.heroFrame(in: space)
    }

    private static func heroOrigin(
        for post: GalleryPost, stream: [GalleryPost], list: UICollectionView,
        cell: @escaping () -> WalletStakeCell?, twin: @escaping () -> WalletStakeCell?
    ) -> SnapFeedHeroOrigin {
        let flies = post.kind != .text
        // ⚠️ THE ROW IS NOT THE PAGE: an author, a snippet and a stake
        // amount. A text post flies the row's own twin (#2988) — a fresh row
        // configured as this one, live, at its size — and the page's words
        // come in after it has faded through the ground.
        let tappedSize = cell()?.bounds.size
        let rowTwin: () -> (any ZoomFlightCard)? = {
            guard let size = cell()?.bounds.size ?? tappedSize, size.width > 0, let row = twin() else { return nil }
            row.frame = CGRect(origin: .zero, size: size)
            UIView.performWithoutAnimation { row.layoutIfNeeded() }
            // A row inside its card (#1494): square, as the row is.
            return ZoomTwinContent(twin: row, cornerRadius: 0)
        }
        return SnapFeedHeroOrigin(
            post: post,
            stream: stream,
            hasHero: true,
            cover: cell()?.heroCover,
            // `.listMedia`: no counter chips riding the card (a tile's
            // furniture flashed over the 48pt thumbnail on landing); its
            // corner is the thumbnail's (`cornerRadius` below).
            style: .listMedia,
            frame: { [weak list] space in
                guard let list else { return nil }
                return frame(of: cell(), card: !flies, list: list, in: space)
            },
            isOnScreen: { [weak list] in
                guard let list else { return false }
                return frame(of: cell(), card: !flies, list: list, in: list) != nil
            },
            setConcealed: { concealed in cell()?.setHeroConcealed(concealed, wholeCard: !flies) },
            // No depth cue for the FLIGHT: the list it would recede is the
            // very surface the landing is measured on (see the PR).
            // The thumbnail's own corner (#1494), concentric with its card.
            cornerRadius: WalletSheetMetrics.thumbnailCorner,
            // ⚠️ A squircle, as the thumbnail's: a radius alone flies a circle's curve.
            cornerCurve: .continuous,
            words: flies ? nil : { _ in rowTwin() }
        )
    }
}
