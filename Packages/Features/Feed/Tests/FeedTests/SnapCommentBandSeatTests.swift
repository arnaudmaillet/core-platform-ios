import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// THE BAND'S SEAT on a media page: edge to edge, and never the reason
/// anything else moves.
@MainActor
struct SnapCommentBandSeatTests {
    private static func chrome(reactions: Int = 8, cues: Int = 2) -> SnapChromeView {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.actionColumn.standColumn(forMedia: true)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 34, right: 0))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("post-1"),
            authorID: ProfileID("profile-1"),
            authorName: "Ana",
            metaText: "@ana · 3m",
            avatarURL: nil,
            caption: "A caption long enough to fill both of its lines beside the reserved floor.",
            mediaURL: URL(string: "mock://media/1"),
            mediaKind: .image,
            thumbnailURL: nil,
            audioText: nil
        ))
        chrome.updateCommentStreams(FeedViewModel.CommentStreams(
            reactions: (0..<reactions).map { TickerCommentModel(id: "r\($0)", text: "fire \($0)") },
            subtitles: (0..<cues).map { SubtitleCue(id: "s\($0)", text: "A whole sentence worth reading \($0).") },
            commentCount: reactions + cues
        ))
        chrome.layoutIfNeeded()
        return chrome
    }

    /// The column hangs off the band's seat: the band's comings and goings
    /// never move it.
    @Test func theColumnDoesNotMoveWithTheBand() {
        let dense = Self.chrome()
        let sparse = Self.chrome(reactions: 0)
        #expect(!dense.debugCommentTicker.isHidden && sparse.debugCommentTicker.isHidden, "the premise")
        #expect(dense.debugSoundStationFrame == sparse.debugSoundStationFrame)
    }

    /// The band runs edge to edge (#3089): its right end is the screen's, as
    /// its left end; no reaction is born in the middle of the page.
    @Test func theBandRunsEdgeToEdge() {
        let chrome = Self.chrome()
        #expect(!chrome.debugWheelInstalled, "a media page shows the emote rail")
        #expect(chrome.debugTickerFrame.minX == 0)
        #expect(chrome.debugTickerFrame.maxX == chrome.bounds.width, "the band ends at \(chrome.debugTickerFrame.maxX)")
        #expect(chrome.debugCommentTicker.clipsToBounds)
        // The subtitles are text: they keep their margin.
        #expect(chrome.debugStreamFrame.maxX < chrome.bounds.width - Spacing.lg)
    }
}
