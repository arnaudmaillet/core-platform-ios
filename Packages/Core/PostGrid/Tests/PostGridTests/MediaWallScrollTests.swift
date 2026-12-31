@testable import PostGrid
import Testing
import UIKit

/// How the media wall moves (#3244).
@MainActor
struct MediaWallScrollTests {
    private final class Posts: NSObject, UICollectionViewDataSource {
        var count = 60
        func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int { count }
        func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            view.dequeueReusableCell(withReuseIdentifier: "tile", for: path)
        }
    }

    @MainActor
    private struct Stage {
        let layout = MediaWallLayout()
        let posts = Posts()
        let wall: UICollectionView
        let scroll: MediaWallScroll

        init(width: CGFloat = 440) {
            wall = UICollectionView(
                frame: CGRect(x: 0, y: 0, width: width, height: 956), collectionViewLayout: layout
            )
            wall.contentInsetAdjustmentBehavior = .never
            wall.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "tile")
            wall.dataSource = posts
            wall.layoutIfNeeded()
            scroll = MediaWallScroll(scrollView: wall, layout: layout)
            scroll.applyReach()
            scroll.standAtFirst()
            wall.layoutIfNeeded()
        }
    }

    @Test(arguments: [CGFloat(320), 375, 440])
    func atRestThreeWholeColumnsFillTheScreen(_ width: CGFloat) throws {
        let stage = Stage(width: width)
        for rest in stage.layout.rests {
            let rested = stage.layout.offsetX(ofRest: rest)
            let screen = CGRect(x: rested, y: stage.layout.middle.y, width: width, height: 1)
            let tiles = try #require(stage.layout.layoutAttributesForElements(in: screen)).map(\.frame)
            let left = try #require(tiles.map(\.minX).min()), right = try #require(tiles.map(\.maxX).max())
            #expect(abs(left - screen.minX) < 0.5, "\(rest)")
            #expect(abs(right - screen.maxX) < 0.5, "\(rest)")
        }
    }

    @Test func theFirstPostStandsInTheMiddle() throws {
        let stage = Stage()
        let first = try #require(stage.layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0)))
        #expect(abs(first.center.x - stage.wall.bounds.midX) < 0.5)
        #expect(abs(first.center.y - stage.wall.bounds.midY) < 0.5)
    }

    /// More posts land: what is on screen stays where it is, and the wall can
    /// go farther.
    @Test func aPageThatLandsMovesNothingOnScreen() {
        let stage = Stage()
        let offset = stage.wall.contentOffset, reach = stage.layout.reach
        let frames = {
            (0..<60).map { stage.layout.layoutAttributesForItem(at: IndexPath(item: $0, section: 0))?.frame }
        }
        let before = frames()
        stage.posts.count = 400
        stage.wall.insertItems(at: (60..<400).map { IndexPath(item: $0, section: 0) })
        stage.wall.layoutIfNeeded()
        stage.scroll.applyReach()
        stage.wall.layoutIfNeeded()
        #expect(stage.wall.contentOffset == offset)
        // Nor at the update after it: UIKit re-bases the offset on the insets.
        stage.posts.count = 420
        stage.wall.insertItems(at: (400..<420).map { IndexPath(item: $0, section: 0) })
        stage.wall.layoutIfNeeded()
        #expect(stage.wall.contentOffset == offset)
        #expect(frames() == before)
        #expect(stage.layout.reach.contains(reach) && stage.layout.reach != reach)
    }

    /// A post is open over the wall: its insets are pinned, and stay.
    @Test func aWallHeldStillKeepsItsInsets() {
        let stage = Stage()
        let inset = stage.wall.contentInset
        stage.scroll.isHeld = { true }
        stage.posts.count = 400
        stage.wall.insertItems(at: (60..<400).map { IndexPath(item: $0, section: 0) })
        stage.wall.layoutIfNeeded()
        stage.scroll.applyReach()
        #expect(stage.wall.contentInset == inset)
    }

    @Test func theLeadingStripIsTheWayBacks() {
        #expect(EdgeYieldingCollectionView.yields(fromX: 5, velocity: CGPoint(x: 300, y: 40)))
        #expect(!EdgeYieldingCollectionView.yields(fromX: 5, velocity: CGPoint(x: 40, y: 300)), "it scrolls from there")
        #expect(!EdgeYieldingCollectionView.yields(fromX: 5, velocity: CGPoint(x: -300, y: 40)))
        #expect(!EdgeYieldingCollectionView.yields(fromX: 60, velocity: CGPoint(x: 300, y: 40)))
    }

    // MARK: - The rules

    @Test func anUnclearDiagonalGoesUpOrDown() {
        #expect(MediaWallScroll.axis(of: CGPoint(x: 10, y: 1)) == .horizontal)
        #expect(MediaWallScroll.axis(of: CGPoint(x: -10, y: 9)) == .vertical)
        #expect(MediaWallScroll.axis(of: CGPoint(x: 1, y: -10)) == .vertical)
        #expect(MediaWallScroll.axis(of: .zero) == .vertical)
    }

    /// One step a swipe, however strong; too short and too slow, it comes back.
    @Test(arguments: [
        (CGFloat(20), CGFloat(6), 1), (300, 0.5, 1), (100, 0, 1), (20, 0.1, -1), (0, 0, -1),
        (-20, -6, -2), (-100, 0, -2), (60, -1, -1)
    ])
    func whereASideSwipeLands(_ moved: CGFloat, _ velocity: CGFloat, _ rest: Int) {
        let rests = [-4, -2, -1, 1, 2]
        let landed = MediaWallScroll.landing(from: -1, moved: moved, velocity: velocity, rests: rests, column: 147)
        #expect(landed == rest)
    }

    @Test func atTheLastRestItComesBack() {
        #expect(MediaWallScroll.landing(from: 2, moved: 90, velocity: 3, rests: [-1, 1, 2], column: 147) == 2)
    }
}
