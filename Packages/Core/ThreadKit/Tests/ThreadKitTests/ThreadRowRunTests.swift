import CoreModels
import Testing
import UIKit
@testable import ThreadKit

/// A conversation's run (#3029), as the row draws it: the first message keeps
/// its face and `Name · hour`; the ones under it draw neither, keep the
/// text's leading edge and sit tight under it — and a recycled row (a text
/// page's liftable comment) is never left grouped.
@MainActor
struct ThreadRowRunTests {
    private static let width: CGFloat = 390

    private func cell(body: String, media: ConversationThreadMedia? = nil, run: ThreadRunPosition) -> (ThreadRowCell, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.width, height: 844))
        let cell = ThreadRowCell(frame: CGRect(x: 0, y: 0, width: Self.width, height: 200))
        window.addSubview(cell)
        cell.row.configure(with: CommentDisplayModel(
            id: "m", authorID: ProfileID("sofia"), authorName: "Sofía Reyes", metaText: "5:18 PM", body: body, avatarURL: nil
        ))
        cell.row.variant = .message
        cell.mediaView.configure(media, delivery: .sent, pipeline: nil)
        cell.setRun(run)
        size(cell)
        return (cell, window)
    }

    private func size(_ cell: ThreadRowCell) {
        let fitted = cell.contentView.systemLayoutSizeFitting(
            CGSize(width: Self.width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        cell.frame.size = CGSize(width: Self.width, height: ceil(fitted.height))
        cell.layoutIfNeeded()
    }

    private func bodyFrame(in cell: ThreadRowCell) -> CGRect {
        cell.row.bodyTextLabel.convert(cell.row.bodyTextLabel.bounds, to: cell)
    }

    @Test func aRowInsideARunDrawsNoHeaderAndKeepsTheTextsLeadingEdge() {
        let (head, headWindow) = cell(body: "sounds good", run: .first)
        let (inside, insideWindow) = cell(body: "Actually, one more thing", run: .middle)
        defer { headWindow.isHidden = true; insideWindow.isHidden = true }

        #expect(head.row.drawsRunHeader)
        #expect(!inside.row.drawsRunHeader)
        #expect(!inside.row.headerTextLabel.isVisibleInRow, "the name line of a run's row is not drawn")
        #expect(abs(bodyFrame(in: inside).minX - bodyFrame(in: head).minX) < 0.5, "the column stays straight")
        #expect(abs(bodyFrame(in: inside).width - bodyFrame(in: head).width) < 0.5)
        // No header above the words: they start at the row's top.
        #expect(bodyFrame(in: inside).minY < bodyFrame(in: head).minY - 10)
        #expect(inside.bounds.height < head.bounds.height - 10)
    }

    /// Tight inside a run, as between runs otherwise: the gap under a row is
    /// the run's only while the run goes on under it.
    @Test func theGapUnderARowIsTheRunsWhileTheRunGoesOn() {
        let (first, w1) = cell(body: "sounds good", run: .first)
        let (alone, w2) = cell(body: "sounds good", run: .alone)
        let (middle, w3) = cell(body: "sounds good", run: .middle)
        let (last, w4) = cell(body: "sounds good", run: .last)
        defer { [w1, w2, w3, w4].forEach { $0.isHidden = true } }
        let saved = ThreadRowCell.rowSpacing - ThreadRowCell.runSpacing
        #expect(saved > 8)
        #expect(abs(alone.bounds.height - first.bounds.height - saved) < 0.5)
        #expect(abs(last.bounds.height - middle.bounds.height - saved) < 0.5)
        #expect(ThreadRowCell.runSpacing <= 4)
    }

    /// VoiceOver still hears who wrote the message and when (grouping is
    /// visual only); a row that draws its name line needs nothing extra.
    @Test func aRunsRowStillSpeaksItsNameAndHour() {
        let (inside, window) = cell(body: "The venue wants a deposit", run: .last)
        defer { window.isHidden = true }
        #expect(inside.spokenRunHeader == "Sofía Reyes · 5:18 PM")
        let (head, headWindow) = cell(body: "sounds good", run: .first)
        defer { headWindow.isHidden = true }
        #expect(head.spokenRunHeader == nil)
    }

    /// A photo on its own inside a run: no empty row above it.
    @Test func aPictureAloneInsideARunStandsAtTheTop() {
        let photo = ConversationThreadMedia(kind: .image, url: nil)
        let (inside, window) = cell(body: "", media: photo, run: .middle)
        defer { window.isHidden = true }
        #expect(inside.row.isHidden)
        let (head, headWindow) = cell(body: "", media: photo, run: .first)
        defer { headWindow.isHidden = true }
        #expect(!head.row.isHidden)
    }

    /// A message sent inside a run: its delivery plays on the hidden name
    /// line, so none of it draws — the hour bounced in over the words
    /// (filmed by the owner, 2026-12-19) — and the run's head draws it again.
    @Test func aMessageSentInsideARunDrawsNoneOfItsDelivery() {
        let (inside, window) = cell(body: "Hdhdb", run: .last)
        defer { window.isHidden = true }
        inside.row.setDelivery(.sending, time: "5:18 PM")
        inside.row.playDelivered(revealing: "5:18 PM", carryingSpinner: false)
        #expect(!inside.row.drawsDeliveryIndicators)
        inside.setRun(.first)
        #expect(inside.row.drawsDeliveryIndicators)
    }

    /// A recycled row goes back to a row of its own: a text page's liftable
    /// comments share this cell, and comments are never grouped.
    @Test func aRecycledRowIsAloneAgain() {
        let (inside, window) = cell(body: "", media: ConversationThreadMedia(kind: .image, url: nil), run: .middle)
        defer { window.isHidden = true }
        inside.prepareForReuse()
        #expect(inside.runPosition == .alone)
        #expect(inside.row.drawsRunHeader)
        #expect(!inside.row.isHidden)
        #expect(inside.spokenRunHeader == nil)
    }
}

private extension UIView {
    /// Shown, and every view above it in the row too.
    var isVisibleInRow: Bool {
        var view: UIView? = self
        while let current = view, !(current is CommentRowView) {
            if current.isHidden { return false }
            view = current.superview
        }
        return true
    }
}
