import UIKit

// A tab's icon plays its animation when a finger selects it (#3179): a tap on
// its segment, the pill let go on it, or a swipe of the pages let go toward it
// (`HeroPageSelector`). A selection made in code (`select(_:)`) plays nothing.
extension PagedTabBar {
    func segmentTapped(_ index: Int) {
        playIcon(at: index)
        selectSegment(index, fromTap: true)
    }

    public func playIcon(at index: Int) {
        guard segments.indices.contains(index) else { return }
        segments[index].playIcon()
    }

    #if DEBUG
    /// Tests: which tab's icon moves.
    public var debugMovingIcon: Int? { segments.firstIndex { $0.animatedGlyph?.isMoving == true } }
    /// Tests: how many times a tab's icon has started.
    public func debugIconStarts(at index: Int) -> Int { segments[index].animatedGlyph?.debugStarts ?? 0 }
    #endif
}
