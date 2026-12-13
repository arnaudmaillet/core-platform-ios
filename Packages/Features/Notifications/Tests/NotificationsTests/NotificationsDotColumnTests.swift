import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import Notifications

/// The unseen dot's own column (#2891, the owner 2026-12-13): every row
/// reserves it, lit or not. The dot's leading edge is on the page's 16 pt
/// line, every face starts at 32 pt, and a row turning read moves nothing.
@MainActor
struct NotificationsDotColumnTests {
    private static let width: CGFloat = 402

    /// A row whose sentence wraps, so a narrower or wider text column would
    /// show as a new height.
    private func model(read: Bool) -> NotificationDisplayModel {
        NotificationDisplayModel(item: NotificationItem(
            id: "n", action: .reaction, senderID: ProfileID("p"), senderName: "Ava Moreau-Lindqvist",
            otherSenderCount: 4, postSubjectID: PostID("post"), isRead: read, createdAt: Date()
        ))
    }

    private func cell(
        read: Bool, direction: UITraitEnvironmentLayoutDirection = .leftToRight,
        size: UIContentSizeCategory = .large
    ) -> NotificationCell {
        let cell = NotificationCell(frame: CGRect(x: 0, y: 0, width: Self.width, height: 72))
        cell.traitOverrides.layoutDirection = direction
        cell.traitOverrides.preferredContentSizeCategory = size
        // Outside a right-to-left app the trait alone does not turn the
        // layout: the views are forced, as the system does for such an app.
        if direction == .rightToLeft { Self.forceRightToLeft(cell) }
        cell.configure(with: model(read: read), imagePipeline: nil)
        fit(cell)
        return cell
    }

    private static func forceRightToLeft(_ view: UIView) {
        view.semanticContentAttribute = .forceRightToLeft
        view.subviews.forEach(forceRightToLeft)
    }

    /// The row at its own height for the width, laid out.
    private func fit(_ cell: NotificationCell) {
        let height = cell.contentView.systemLayoutSizeFitting(
            CGSize(width: Self.width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        cell.frame.size.height = height
        cell.layoutIfNeeded()
    }

    /// `view`'s frame in the cell, measured from the row's LEADING edge.
    private func leadingFrame(_ view: UIView, in cell: NotificationCell) -> CGRect {
        var frame = view.convert(view.bounds, to: cell)
        if cell.effectiveUserInterfaceLayoutDirection == .rightToLeft {
            frame.origin.x = cell.bounds.width - frame.maxX
        }
        return frame
    }

    @Test(arguments: [false, true])
    func everyFaceStartsAt32AndTheDotOnThe16Line(read: Bool) {
        let cell = cell(read: read)
        #expect(abs(leadingFrame(cell.avatar, in: cell).minX - 32) < 0.5, "the face is not on the 32 pt column")
        let dot = leadingFrame(cell.unseenDot, in: cell)
        #expect(abs(dot.minX - 16) < 0.5, "the dot's leading edge is not on the 16 pt line")
        #expect(abs(dot.width - 8) < 0.5)
        #expect(cell.showsUnseenDot == !read)
    }

    @Test func aRowTurningReadMovesNothing() {
        let cell = cell(read: false)
        let height = cell.bounds.height
        let face = cell.avatar.convert(cell.avatar.bounds, to: cell)
        let text = cell.textColumn.convert(cell.textColumn.bounds, to: cell)
        #expect(cell.showsUnseenDot)

        cell.configure(with: model(read: true), imagePipeline: nil)
        fit(cell)

        #expect(!cell.showsUnseenDot, "the dot stayed")
        #expect(abs(cell.bounds.height - height) < 0.5, "the row changed height")
        #expect(cell.avatar.convert(cell.avatar.bounds, to: cell) == face, "the face moved")
        #expect(cell.textColumn.convert(cell.textColumn.bounds, to: cell) == text, "the sentence moved or re-wrapped")
    }

    @Test func rightToLeftMirrorsTheColumn() throws {
        let cell = cell(read: false, direction: .rightToLeft)
        try #require(cell.effectiveUserInterfaceLayoutDirection == .rightToLeft, "guard: a right-to-left row")
        let dot = cell.unseenDot.convert(cell.unseenDot.bounds, to: cell)
        let face = cell.avatar.convert(cell.avatar.bounds, to: cell)
        #expect(abs(Self.width - dot.maxX - 16) < 0.5, "the dot is not 16 pt from the right edge")
        #expect(abs(Self.width - face.maxX - 32) < 0.5, "the face is not 32 pt from the right edge")
    }

    /// At the app's text-size ceiling the column keeps its size and the dot
    /// its place, centred on the face.
    @Test func theColumnDoesNotGrowWithTheTextSize() {
        let cell = cell(read: false, size: .accessibilityExtraExtraExtraLarge)
        let dot = leadingFrame(cell.unseenDot, in: cell)
        let face = leadingFrame(cell.avatar, in: cell)
        #expect(abs(dot.minX - 16) < 0.5)
        #expect(abs(dot.width - 8) < 0.5)
        #expect(abs(face.minX - 32) < 0.5)
        #expect(abs(dot.midY - face.midY) < 0.5, "the dot is not centred on the face")
    }

    /// The select mode (#2730): the circle comes in on the 16 pt line and the
    /// dot slides away from it. Through the whole slide — the spring's
    /// overshoot included — the visible circle and the dot keep a gap, in
    /// either direction. UIKit animates a transform's translation and scale
    /// each from start to end, so the slide is sampled that way.
    @Test(arguments: [UITraitEnvironmentLayoutDirection.leftToRight, .rightToLeft])
    func theCircleNeverTouchesTheDot(direction: UITraitEnvironmentLayoutDirection) throws {
        let cell = cell(read: false, direction: direction)
        try #require(
            (cell.effectiveUserInterfaceLayoutDirection == .rightToLeft) == (direction == .rightToLeft),
            "guard: the row's direction"
        )
        let mark = cell.selectionMark, dot = cell.unseenDot
        cell.isSelecting = false
        cell.applySelectPlacement()
        let (markFrom, dotFrom, alphaFrom) = (mark.transform, dot.transform, mark.alpha)
        cell.isSelecting = true
        cell.applySelectPlacement()
        let (markTo, dotTo, alphaTo) = (mark.transform, dot.transform, mark.alpha)
        // The views' frames with no transform, measured from the leading edge.
        let markRest = leadingFrame(mark, untransformed: true, in: cell)
        let dotRest = leadingFrame(dot, untransformed: true, in: cell)
        let sign: CGFloat = direction == .rightToLeft ? -1 : 1

        for step in 0...22 {
            let progress = CGFloat(step) / 20
            let alpha = alphaFrom + (alphaTo - alphaFrom) * progress
            guard alpha > 0.01 else { continue }
            let markNow = Self.frame(markRest, from: markFrom, to: markTo, at: progress, sign: sign)
            let dotNow = Self.frame(dotRest, from: dotFrom, to: dotTo, at: progress, sign: sign)
            #expect(
                dotNow.minX - markNow.maxX >= Spacing.sm,
                "at \(progress) of the slide the dot (\(dotNow.minX)) is on the circle (\(markNow.maxX))"
            )
        }
        // At rest in the mode: the circle on the 16 pt line, the dot past it.
        let selected = Self.frame(markRest, from: markFrom, to: markTo, at: 1, sign: sign)
        #expect(abs(selected.minX - 16) < 0.5, "the circle is not on the 16 pt line")
    }

    private func leadingFrame(_ view: UIView, untransformed: Bool, in cell: NotificationCell) -> CGRect {
        let saved = view.transform
        view.transform = .identity
        defer { view.transform = saved }
        return leadingFrame(view, in: cell)
    }

    /// `rest` (leading-measured) under the transform `progress` of the way
    /// from `from` to `to`, scaled about its centre.
    private static func frame(
        _ rest: CGRect, from: CGAffineTransform, to: CGAffineTransform, at progress: CGFloat, sign: CGFloat
    ) -> CGRect {
        let slide = (from.tx + (to.tx - from.tx) * progress) * sign
        let scale = from.a + (to.a - from.a) * progress
        let width = rest.width * scale
        return CGRect(x: rest.midX + slide - width / 2, y: rest.minY, width: width, height: rest.height)
    }
}
