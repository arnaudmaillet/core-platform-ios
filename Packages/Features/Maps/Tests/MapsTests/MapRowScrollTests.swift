import CoreModels
import Foundation
import Testing
import UIKit
@testable import Maps

/// The row scrolls under the finger alone (#2703, the owner 2026-12-04:
/// "la scrollview des avatars n'est pas très fluide si je scroll beaucoup de
/// fois dessus … doit être prioritaire sur tout le reste").
@MainActor
struct MapRowScrollTests {
    /// A scroller whose finger the test decides, recording every offset it
    /// is asked to animate to.
    private final class Scroller: UICollectionView, UICollectionViewDataSource {
        var fingerDown = false
        var animatedTargets: [CGFloat] = []

        override var isTracking: Bool { fingerDown }

        init(items: Int) {
            let layout = UICollectionViewFlowLayout()
            layout.scrollDirection = .horizontal
            layout.itemSize = CGSize(width: 36, height: 36)
            layout.minimumLineSpacing = 8
            super.init(frame: CGRect(x: 0, y: 0, width: 300, height: 48), collectionViewLayout: layout)
            self.items = items
            contentInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)
            register(UICollectionViewCell.self, forCellWithReuseIdentifier: "cell")
            dataSource = self
            layoutIfNeeded()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        private var items = 0

        override func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
            if animated { animatedTargets.append(contentOffset.x) }
            super.setContentOffset(contentOffset, animated: false)
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath)
        }
    }

    /// THE STUTTER: a finger that stops a deceleration is reported as its end
    /// with the finger still down; the snap waits for the release instead of
    /// animating under the drag that follows.
    @Test func aFingerOnTheRowNeverStartsASnap() {
        let scroller = Scroller(items: 20)
        scroller.contentOffset = CGPoint(x: 101, y: 0)
        // Setting the inset up animates UIKit's own adjustment: not ours.
        scroller.animatedTargets = []
        scroller.fingerDown = true
        MapBarSnap.settle(scroller)
        #expect(scroller.animatedTargets.isEmpty, "no snap under a finger")
        #expect(scroller.contentOffset.x == 101)

        scroller.fingerDown = false
        MapBarSnap.settle(scroller)
        // Items every 44 pt, flush against the 16 pt margin: 132 - 16 = 116
        // is the nearest.
        #expect(scroller.animatedTargets == [116], "the release snaps home")
    }

    private static func row(friend: Int? = nil) -> MapRowContent {
        MapRowContent(entries: (0..<20).map { index in
            .person(MapRowContent.Person(
                favorite: MapFavorite(profileID: ProfileID("p\(index)"), title: "P\(index)", handle: "p\(index)"),
                isFriend: index == friend, isFavorite: false
            ))
        })
    }

    private func makeBar() -> MapFilterBarView {
        let bar = MapFilterBarView()
        bar.frame = CGRect(x: 0, y: 0, width: 300, height: MapFilterBarView.barHeight)
        bar.setContent(Self.row())
        bar.layoutIfNeeded()
        return bar
    }

    /// Nothing the map does moves the row: new people, a friend flag, a
    /// selection the row already shows — the offset the finger left stays.
    @Test func theOffsetSurvivesAReloadAndASelection() {
        let bar = makeBar()
        let scroller = bar.debugScrollView
        scroller.setContentOffset(CGPoint(x: 120, y: 0), animated: false)
        bar.setContent(Self.row(friend: 3))
        bar.layoutIfNeeded()
        #expect(scroller.contentOffset.x == 120, "a content update keeps the offset")
        // p4 sits at 52 × 4 = 208 in the content (bubbles 44 pt, 8 apart):
        // on screen.
        bar.setSelection(.person(ProfileID("p4")), animated: false)
        bar.setSelection(nil, animated: false)
        #expect(scroller.contentOffset.x == 120, "a selection on screen keeps the offset")
    }

    /// THE PRIORITY: a pan on any view holding the row waits for the row's
    /// touch; the row's own recognizers, the window's, taps and pans beside
    /// the row are left alone.
    @Test func everyDragAroundTheRowWaitsForIt() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let screen = UIView()
        let beside = UIView()
        let row = UIView()
        let cell = UIView()
        window.addSubview(screen)
        screen.addSubview(beside)
        screen.addSubview(row)
        row.addSubview(cell)
        func pan(on view: UIView) -> UIPanGestureRecognizer {
            let pan = UIPanGestureRecognizer()
            view.addGestureRecognizer(pan)
            return pan
        }
        #expect(MapRowTouchPriority.outranks(pan(on: screen), row: row), "the screen's drag (a back swipe, a drawer)")
        #expect(!MapRowTouchPriority.outranks(pan(on: row), row: row), "the row's own scroll")
        #expect(!MapRowTouchPriority.outranks(pan(on: cell), row: row), "a cell's")
        #expect(!MapRowTouchPriority.outranks(pan(on: window), row: row), "the system's, on the window")
        #expect(!MapRowTouchPriority.outranks(pan(on: beside), row: row), "a drag beside the row never shares its touch")
        let tap = UITapGestureRecognizer()
        screen.addGestureRecognizer(tap)
        #expect(!MapRowTouchPriority.outranks(tap, row: row), "a tap is no drag")

        // The real row carries it, and it never claims a touch for itself.
        let bar = makeBar()
        #expect(bar.touchPriority.view === bar.debugScrollView)
        #expect(!bar.touchPriority.cancelsTouchesInView)
        #expect(!bar.touchPriority.canPrevent(bar.debugScrollView.panGestureRecognizer))
    }
}
