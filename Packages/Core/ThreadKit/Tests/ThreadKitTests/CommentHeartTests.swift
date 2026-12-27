import DesignSystem
import Testing
import UIKit
@testable import ThreadKit

/// A comment's heart (#3179): it moves when it is tapped, and only then.
@MainActor
struct CommentHeartTests {
    private let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 400))

    private func row() -> CommentRowView {
        let row = CommentRowView()
        row.frame = CGRect(x: 0, y: 50, width: 390, height: 80)
        window.addSubview(row)
        window.isHidden = false
        row.setLiked(false, count: 3, readsAsToggle: true, of: "a")
        window.layoutIfNeeded()
        return row
    }

    @Test func aTapPlaysTheHeartAndASecondTurnsItRound() {
        let row = row()
        var isLiked = false, taps = 0
        row.onLikeTap = {
            taps += 1
            isLiked.toggle()
            row.setLiked(isLiked, count: isLiked ? 4 : 3, readsAsToggle: true, of: "a")
        }
        row.debugTapLike()
        #expect(row.debugHeartMoves && row.likeButton.accessibilityTraits.contains(.selected), "the state waits for nothing")
        for _ in 0 ..< 9 { row.debugTapLike() }
        #expect(taps == 10 && !isLiked && !row.likeButton.accessibilityTraits.contains(.selected))
    }

    /// Scrolling, a refresh and the server's own states make no icon and move
    /// nothing: a row costs what it did until its heart is tapped.
    @Test func whatNobodyTappedStaysStillAndCostsNothing() {
        let row = row()
        for turn in 0 ..< 50 {
            row.prepareForReuse()
            row.setLiked(turn.isMultiple(of: 2), count: turn, readsAsToggle: true, of: "comment \(turn)")
            #expect(!row.debugHeartHasIcon)
        }
        row.onLikeTap = {}
        row.debugTapLike()
        #expect(!row.debugHeartMoves, "a tap that changes nothing")
    }

    @Test func aReusedRowAndAnotherCommentStopIt() {
        let row = row()
        row.onLikeTap = { row.setLiked(true, count: 4, of: "a") }
        row.debugTapLike()
        #expect(row.debugHeartMoves)
        row.setLiked(false, count: 0, of: "b")
        #expect(!row.debugHeartMoves, "another comment took the motion")
        row.onLikeTap = { row.setLiked(true, count: 4, of: "b") }
        row.debugTapLike()
        #expect(row.debugHeartMoves)
        row.prepareForReuse()
        #expect(!row.debugHeartMoves)
    }

    /// A refresh of the same comment, the same state, leaves the motion alone.
    @Test func aRefreshOfTheSameStateDoesNotCutIt() {
        let row = row()
        row.onLikeTap = { row.setLiked(true, count: 4, of: "a") }
        row.debugTapLike()
        row.setLiked(true, count: 5, of: "a")
        #expect(row.debugHeartMoves)
    }
}
