import DesignSystem
import Testing
import UIKit
@testable import Search

/// "Clear all" scrolls with the list; only the "Recent" title pins (the
/// owner, on device, 2026-12-12, #2853). A plain list pins the WHOLE header,
/// so `ExploreSectionHeaderView` translates its action back by the pin's
/// carry: in a real list in a window, the action keeps the rows' pace while
/// the title stays put.
@MainActor
struct SearchClearAllScrollsTests {
    /// Section 0 has no header, so Recent's starts below the top and rests
    /// before it pins; Suggestions follows with a header and no action.
    @MainActor
    private final class Host {
        static let recent = 1
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        let list: UICollectionView
        private let dataSource: UICollectionViewDiffableDataSource<Int, Int>

        init() {
            let sections: [Int: SearchSection] = [Self.recent: .recent, 2: .suggestions]
            list = UICollectionView(
                frame: window.bounds, collectionViewLayout: ExploreLayout.make { sections[$0] != nil }
            )
            list.contentInsetAdjustmentBehavior = .never
            let rows = UICollectionView.CellRegistration<UICollectionViewListCell, Int> { cell, _, item in
                var content = cell.defaultContentConfiguration()
                content.text = "row \(item)"
                cell.contentConfiguration = content
            }
            let headers = UICollectionView.SupplementaryRegistration<ExploreSectionHeaderView>(
                elementKind: UICollectionView.elementKindSectionHeader
            ) { header, _, indexPath in
                let section = sections[indexPath.section]
                header.configure(title: section?.title, actionTitle: section?.actionTitle)
            }
            dataSource = UICollectionViewDiffableDataSource(collectionView: list) { list, indexPath, item in
                list.dequeueConfiguredReusableCell(using: rows, for: indexPath, item: item)
            }
            dataSource.supplementaryViewProvider = { list, _, indexPath in
                list.dequeueConfiguredReusableSupplementary(using: headers, for: indexPath)
            }
            var snapshot = NSDiffableDataSourceSnapshot<Int, Int>()
            snapshot.appendSections([0, Self.recent, 2])
            snapshot.appendItems(Array(0..<4), toSection: 0)
            snapshot.appendItems(Array(100..<130), toSection: Self.recent)
            snapshot.appendItems(Array(200..<230), toSection: 2)
            dataSource.apply(snapshot, animatingDifferences: false)

            let root = UIViewController()
            root.view.addSubview(list)
            window.rootViewController = root
            window.isHidden = false
            window.layoutIfNeeded()
            list.layoutIfNeeded()
        }

        func close() {
            window.rootViewController = nil
            window.isHidden = true
        }

        func scroll(to offset: CGFloat) {
            list.contentOffset = CGPoint(x: 0, y: offset)
            list.layoutIfNeeded()
        }

        var recentHeader: ExploreSectionHeaderView? {
            list.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionHeader,
                at: IndexPath(item: 0, section: Self.recent)
            ) as? ExploreSectionHeaderView
        }

        /// Where the Recent header stands unpinned: its first row's top less
        /// its own height.
        var recentNaturalTop: CGFloat? {
            guard let header = recentHeader,
                  let row = list.layoutAttributesForItem(at: IndexPath(item: 0, section: Self.recent))
            else { return nil }
            return row.frame.minY - header.bounds.height
        }

        func onScreen(_ view: UIView) -> CGRect { view.convert(view.bounds, to: window) }
    }

    private func near(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool { abs(lhs - rhs) < 0.5 }

    @Test func atRestTheActionSitsBesideTheTitle() throws {
        let host = Host()
        defer { host.close() }
        let header = try #require(host.recentHeader)
        let naturalTop = try #require(host.recentNaturalTop)
        #expect(naturalTop > 0, "Recent starts below the top, so it rests before it pins")
        #expect(near(header.frame.minY, naturalTop))

        let action = header.debugActionButton
        let title = host.onScreen(header.debugPill)
        let clearAll = host.onScreen(action)
        #expect(!action.isHidden)
        #expect(action.transform == .identity)
        #expect(clearAll.minX >= title.maxX, "beside the title, on its trailing side")
        #expect(near(clearAll.midY, title.midY), "on the title's line: \(clearAll.midY) vs \(title.midY)")
    }

    /// ⚠️ Every measure is read afresh after each scroll: the rows above
    /// Recent take their self-sized height only once the list first scrolls
    /// (UIKit lays them at their estimate until then), which moves Recent's
    /// natural top — and UIKit moves the offset with it — by ~60 pt.
    @Test func oncePinnedTheActionLeavesWithTheRowsWhileTheTitleStays() throws {
        let host = Host()
        defer { host.close() }
        let header = try #require(host.recentHeader)
        let action = header.debugActionButton
        // Where the action stands in its header, unpinned.
        let actionInHeader = host.onScreen(action).minY - host.onScreen(header).minY

        // Short of the section's top: nothing pins, nothing moves apart.
        host.scroll(to: try #require(host.recentNaturalTop) - 40)
        var natural = try #require(host.recentNaturalTop)
        #expect(near(header.frame.minY, natural))
        #expect(action.transform == .identity)
        #expect(near(host.onScreen(action).minY, natural - host.list.contentOffset.y + actionInHeader))

        var pinnedTitle: CGFloat?
        var lastCarry: CGFloat = 0
        for _ in 0..<3 {
            host.scroll(to: host.list.contentOffset.y + 80)
            let pinned = try #require(host.recentHeader)
            #expect(pinned === header)
            natural = try #require(host.recentNaturalTop)
            let offset = host.list.contentOffset.y
            #expect(near(pinned.frame.minY, offset), "the header pins at the list's top")
            let carry = pinned.frame.minY - natural
            #expect(carry > lastCarry + 40, "the pin carries the header further: \(carry)")
            lastCarry = carry

            #expect(near(action.transform.ty, -carry), "back by the carry: \(action.transform.ty) vs \(-carry)")
            #expect(action.transform.tx == 0)
            // On screen the action keeps the rows' pace, where it would be
            // had the header never pinned.
            let clearAll = host.onScreen(action).minY
            let unpinned = natural - offset + actionInHeader
            #expect(near(clearAll, unpinned), "\(clearAll) vs \(unpinned)")
            // The title does not move.
            let title = host.onScreen(pinned.debugPill).minY
            if let pinnedTitle { #expect(near(title, pinnedTitle), "the title stays pinned: \(title)") }
            pinnedTitle = title
        }

        host.scroll(to: 0)
        let back = try #require(host.recentHeader)
        natural = try #require(host.recentNaturalTop)
        #expect(near(back.frame.minY, natural))
        #expect(back.debugActionButton.transform == .identity)
        #expect(near(host.onScreen(back.debugActionButton).minY, natural + actionInHeader))
    }

    @Test func aReusedHeaderStartsAtIdentity() throws {
        let host = Host()
        host.scroll(to: try #require(host.recentNaturalTop) + 120)
        let header = try #require(host.recentHeader)
        let carry = header.frame.minY - (try #require(host.recentNaturalTop))
        #expect(carry > 40)
        #expect(near(header.debugActionButton.transform.ty, -carry))
        host.close()

        header.prepareForReuse()
        #expect(header.debugActionButton.transform == .identity)
    }
}
