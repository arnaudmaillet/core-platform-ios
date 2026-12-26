import DesignSystem
import LaunchArguments
import UIKit

/// One level of zoom for the whole picker (#3163): kept from one opening to the
/// next, the same in every album, and nothing else moving while a pinch
/// changes it.
///
/// A page runs its own pinch (`MediaAlbumPageView+Zoom`); this is what the pages
/// have in common. The same for a post and for a conversation, the picker being
/// the same screen.
@MainActor
final class MediaPickerGridZoom {
    private let store: MediaGridLevelStore
    private(set) var level: MediaGridLevel
    /// Every album's thumbnails: a photo seen in one is not read again in another.
    let pictures = MediaTilePictures()

    private var pages: [MediaAlbumPageView] = []
    private weak var pager: HorizontalPagerView?
    private weak var bar: UIView?

    init(store: MediaGridLevelStore = MediaGridLevelStore()) {
        self.store = store
        level = store.level
        #if DEBUG
        if let columns = LaunchArgument.uploadGridLevel.intValue(in: ProcessInfo.processInfo.arguments),
           let asked = MediaGridLevel(columns: columns) {
            level = asked
        }
        #endif
    }

    /// - Parameter bar: the album strip, which moves the pages too.
    func attach(to pages: [MediaAlbumPageView], pager: HorizontalPagerView, bar: UIView) {
        self.pages = pages
        self.pager = pager
        self.bar = bar
        for (index, page) in pages.enumerated() {
            page.zoom.mayBegin = { [weak self] in self?.isInFront(index) ?? false }
            page.zoom.onHold = { [weak self] in self?.hold($0) }
            page.zoom.onLevel = { [weak self] in self?.share($0) }
        }
    }

    /// ⚠️ A pinch during a swipe stops it, and the pager lands on the page most
    /// in view: only that one may take the fingers, or the photos would be
    /// pinched on their way off the screen.
    private func isInFront(_ index: Int) -> Bool {
        guard let pager, pager.bounds.width > 0, pages.indices.contains(index) else { return true }
        return abs(distance(to: index, in: pager)) < pager.bounds.width / 2
    }

    /// How far a page is from standing in the middle of the pager.
    private func distance(to index: Int, in pager: HorizontalPagerView) -> CGFloat {
        pages[index].convert(pages[index].bounds, to: pager).midX - pager.bounds.midX
    }

    private func hold(_ isHeld: Bool) {
        guard let pager else { return }
        pager.isPagingEnabled = !isHeld
        bar?.isUserInteractionEnabled = !isHeld
        if isHeld {
            // The swipe it stopped ends on a page, not between two.
            pager.settleAfterScrub(velocityInPages: 0)
        } else if pages.indices.contains(pager.activeIndex), abs(distance(to: pager.activeIndex, in: pager)) > 0.5 {
            // Still on its way, or cut short: there now.
            pager.reassertActivePage()
        }
    }

    private func share(_ level: MediaGridLevel) {
        self.level = level
        store.level = level
        for page in pages { page.setLevel(level) }
    }
}
