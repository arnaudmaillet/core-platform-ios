import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import Notifications

/// A first page held until the test lets it go, so the skeleton and then
/// the list can be read in turn.
private actor HeldProvider: NotificationsProviding {
    private var released = false

    func loadNotifications(limit: Int32, after pageToken: String?) async throws -> NotificationsPage {
        while !released { try await Task.sleep(for: .milliseconds(5)) }
        let now = Date()
        let items = (0..<12).map { index in
            NotificationItem(
                id: "n\(index)", action: .reaction, senderID: ProfileID("p\(index)"), senderName: "Ava",
                otherSenderCount: 0, postSubjectID: PostID("post-\(index)"), isRead: true,
                createdAt: now.addingTimeInterval(-Double(index) * 60)
            )
        }
        return NotificationsPage(items: items, nextPageToken: nil)
    }
    func letGo() { released = true }
    func markAllRead() async throws {}
    func unreadCount() async throws -> Int { 0 }
}

/// The notifications' skeleton draws the list's own grid (#2880): its band
/// where "New" lands, its rows where the rows land, nothing under the large
/// title or the toolbar. Pinned to the view's edges, its first rows ran
/// under the title and its last under the Mute toolbar. Its faces start
/// where the rows' do, past the unseen dot's column (#2891).
@MainActor
@Suite(.serialized)
struct NotificationsSkeletonGridTests {
    @Test func theSkeletonsFirstBandAndRowsStandWhereTheListsLand() async throws {
        let provider = HeldProvider()
        let time = ManualLoadingClock()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let controller = NotificationsViewController(
            viewModel: NotificationsViewModel(repository: provider), imagePipeline: nil
        )
        controller.skeletonClock = time.clock
        // The drawer's stack (`NotificationsDrawer`): a large title, and a
        // toolbar at the foot as the Mute bar stands.
        let navigation = UINavigationController(rootViewController: controller)
        navigation.navigationBar.prefersLargeTitles = true
        navigation.setToolbarHidden(false, animated: false)
        window.rootViewController = navigation
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.isHidden = true
        }
        time.advance(LoadingTiming.skeletonDelay * 2)
        #expect(controller.debugShowsSkeleton)
        let skeleton = try #require(controller.view.subviews.lazy.compactMap { $0 as? PersonListSkeletonView }.first)
        let view: UIView = controller.view
        let bands = skeleton.debugBandFrames(in: view)
        let faces = skeleton.debugAvatarFrames(in: view)
        #expect(faces.count == bands.count - 1, "guard: a face per row")
        for face in faces {
            #expect(abs(face.minX - NotificationCell.Metrics.faceLeading) < 0.5, "a bone face is off the 32 pt column")
        }

        // Nothing under the large title or the toolbar.
        let safe = view.bounds.inset(by: view.safeAreaInsets)
        #expect(view.safeAreaInsets.top > 100, "no large title over the list")
        #expect(skeleton.frame.minY >= safe.minY - 0.5, "the skeleton runs under the large title")
        #expect(skeleton.frame.maxY <= safe.maxY + 0.5, "the skeleton runs under the toolbar")

        // The list lands: its header and rows where the bands were.
        await provider.letGo()
        time.advance(LoadingTiming.minimum * 2)
        let list = controller.collectionView
        for _ in 0..<500 where list.isHidden || list.numberOfSections == 0 {
            try await Task.sleep(for: .milliseconds(10))
            time.advance(LoadingTiming.minimum)
        }
        list.layoutIfNeeded()
        let header = try #require(list.supplementaryView(
            forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: 0)
        ))
        let headerFrame = header.convert(header.bounds, to: view)
        #expect(abs(bands[0].minY - headerFrame.minY) < 0.5, "the band is not where \"New\" lands")
        #expect(abs(bands[0].height - headerFrame.height) < 0.5)
        for item in 0..<3 {
            let cell = try #require(list.cellForItem(at: IndexPath(item: item, section: 0)))
            let row = cell.convert(cell.bounds, to: view)
            #expect(abs(bands[item + 1].minY - row.minY) < 0.5, "skeleton row \(item) is not where row \(item) lands")
            #expect(abs(bands[item + 1].height - row.height) < 0.5, "skeleton row \(item) is not the row's pitch")
            let face = try #require((cell as? NotificationCell)?.avatar)
            let faceFrame = face.convert(face.bounds, to: view)
            #expect(
                abs(faces[item].minX - faceFrame.minX) < 0.5, "skeleton face \(item) moves sideways as row \(item) lands"
            )
        }
    }
}
