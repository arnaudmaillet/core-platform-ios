import CoreModels
import Testing
import UIKit
@testable import Feed

/// THE MEDIA IS A PURE FUNCTION OF THE SHEET'S POSITION (#3017). The owner's
/// films: on the way in the media stood still for ~5 frames while the sheet
/// climbed over it, then shrank late; on the way out it reached full width
/// with the sheet at mid-screen and landed after the sheet had gone. Here the
/// media's frame is read as the page draws it, frame by frame, for a sheet
/// moving at the app's pace (12 frames) and at UIKit's (26), both ways — no
/// time anywhere but the sheet's position.
@MainActor
@Suite(.serialized)
struct CommentsSheetFollowTests {
    private static let height: CGFloat = 874
    private static let width: CGFloat = 402
    private static let gap = CommentsSheetLayout.standard.mediaGap
    private static let margin = CommentsSheetLayout.standard.mediaSideMargin
    /// Under a third of a pixel at 3×: what the layout's floating point leaves
    /// over a frame at rest.
    private static let subPixel: CGFloat = 0.25

    // MARK: - The pure functions

    @Test func theMediasShareStartsAtTheScreensEdgeAndEndsAtTheRest() {
        let rest: CGFloat = 350
        #expect(CommentsSheetFollow.progress(sheetTop: Self.height, screenHeight: Self.height, restTop: rest, gap: Self.gap) == 0)
        #expect(CommentsSheetFollow.progress(sheetTop: rest, screenHeight: Self.height, restTop: rest, gap: Self.gap) == 1)
        // Above the rest (pulled up, on the keys): held at 1.
        #expect(CommentsSheetFollow.progress(sheetTop: 200, screenHeight: Self.height, restTop: rest, gap: Self.gap) == 1)
    }

    /// Monotonic, and never faster than the sheet by more than the gap's
    /// opening: no frame of the media outruns the sheet's own step.
    @Test func theMediasShareMovesWithTheSheetNeverInAJump() {
        let rest: CGFloat = 350
        let travel = Self.height - rest
        var previous: CGFloat = 0
        var top = Self.height
        while top >= rest {
            let share = CommentsSheetFollow.progress(sheetTop: top, screenHeight: Self.height, restTop: rest, gap: Self.gap)
            #expect(share >= previous - 0.000_001, "went back at \(top)")
            // 1 pt of sheet moves the media's share by at most 1 pt's worth,
            // plus the gap opening over the first tenth of the way.
            let most = (1 + Self.gap / (CommentsSheetFollow.gapOpensOver * travel)) / travel + 0.000_01
            #expect(share - previous <= most, "a jump of \(share - previous) at \(top)")
            previous = share
            top -= 1
        }
    }

    @Test func theInterfaceGoesOverTheFirstThirtyPercentAndComesBackOverTheLast() {
        #expect(CommentsSheetFollow.interfaceHidden(progress: 0) == 0)
        #expect(CommentsSheetFollow.interfaceHidden(progress: 0.3) == 1)
        #expect(CommentsSheetFollow.interfaceHidden(progress: 0.8) == 1)
        let half = CommentsSheetFollow.interfaceHidden(progress: 0.15)
        #expect(half > 0.4 && half < 0.6)
        var previous: CGFloat = 0
        for step in 0...300 {
            let hidden = CommentsSheetFollow.interfaceHidden(progress: CGFloat(step) / 1000)
            #expect(hidden >= previous && hidden - previous < 0.02, "the interface popped at \(step)")
            previous = hidden
        }
    }

    @Test func theRoomIsTheRestingSheetsWhileItClimbsAndTheSheetsAboveIt() {
        #expect(CommentsSheetFollow.roomBottom(sheetTop: 700, restTop: 350) == 350)
        #expect(CommentsSheetFollow.roomBottom(sheetTop: 300, restTop: 350) == 300)
    }

    // MARK: - The page as it draws the media

    private func makeCell(aspect: CGSize) -> (SnapFeedCell, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        let feed = UIViewController()
        window.rootViewController = feed
        window.isHidden = false
        let cell = SnapFeedCell(frame: window.bounds)
        feed.view.addSubview(cell)
        cell.commentsSheetPose.debugFrameClip(aspect: aspect)
        return (cell, window)
    }

    /// The sheet's top at `frame` of `frames`, rising from the screen's
    /// bottom edge to `rest` on an ease-out (or the reverse, leaving).
    private static func sheetTop(_ frame: Int, of frames: Int, rest: CGFloat, rising: Bool) -> CGFloat {
        let elapsed = CGFloat(frame) / CGFloat(frames)
        let eased = rising ? 1 - pow(1 - elapsed, 3) : 1 - elapsed * elapsed * elapsed
        return Self.height - (Self.height - rest) * eased
    }

    /// The page drawn for the sheet's top at `top`, as the session draws it
    /// (`SnapCommentsSheetSession.follow`), and the picture's frame on the
    /// screen.
    private static func draw(_ cell: SnapFeedCell, sheetTop top: CGFloat, rest: CGFloat) -> CGRect? {
        let progress = CommentsSheetFollow.progress(sheetTop: top, screenHeight: height, restTop: rest, gap: gap)
        let regionTop = CommentsSheetFollow.roomBottom(sheetTop: top, restTop: rest)
        let region = CGRect(x: margin, y: 0, width: width - 2 * margin, height: max(regionTop - gap, 64))
        let pose = CommentsSheetPose(
            progress: progress, region: region, out: 0, towardsPreview: 0,
            interface: CommentsSheetFollow.interfaceHidden(progress: progress)
        )
        cell.commentsSheetPose.setCommentsSheetLayout(pose, sheetCornerRadius: 38, previewCornerRadius: 20)
        return cell.commentsSheetPose.commentsSheetPictureFrame
    }

    /// Where a shape's sheet rests (no safe areas in the test window).
    private static func rest(for aspect: CGSize, cell: SnapFeedCell) -> CGFloat {
        let resting = SnapCommentsSheetSession.restingHeight(
            screen: CGSize(width: width, height: height), safeArea: .zero,
            picture: cell.commentsSheetPose.commentsSheetPictureSize
        )
        return height - resting
    }

    nonisolated static let shapes: [CGSize] = [CGSize(width: 9, height: 16), CGSize(width: 4, height: 3)]

    /// ⚠️ IN EVERY FRAME OF AN OPENING, at the app's pace (12 frames) and
    /// UIKit's (26): a media filling the page keeps its bottom the gap above
    /// the sheet's top (± 2 pt, the gap opening over the first tenth) — one
    /// the page letterboxes (4:3) is never under the sheet — its width only
    /// shrinks, and no frame moves an edge by more than the sheet's own step.
    /// The old page left a 9:16 clip ~47 pt under the rising sheet.
    @Test(arguments: [12, 26], CommentsSheetFollowTests.shapes)
    func theMediaRidesTheRisingSheetFrameForFrame(frames: Int, aspect: CGSize) throws {
        let (cell, window) = makeCell(aspect: aspect)
        defer { window.isHidden = true }
        let rest = Self.rest(for: aspect, cell: cell)
        let fills = try #require(cell.commentsSheetPose.commentsSheetRestingPictureFrame).height >= Self.height - 0.5
        var previous = try #require(Self.draw(cell, sheetTop: Self.height, rest: rest))
        var previousTop = Self.height
        for frame in 1...frames {
            let top = Self.sheetTop(frame, of: frames, rest: rest, rising: true)
            let shown = try #require(Self.draw(cell, sheetTop: top, rest: rest))
            let travelled = (Self.height - top) / (Self.height - rest)
            if !fills {
                #expect(shown.maxY <= top + 0.5, "frame \(frame): under the sheet")
            } else if travelled >= CommentsSheetFollow.gapOpensOver {
                #expect(abs(shown.maxY - (top - Self.gap)) <= 2, "frame \(frame): media bottom \(shown.maxY), sheet top \(top)")
            } else {
                #expect(shown.maxY <= top + 0.5 && shown.maxY >= top - Self.gap - 0.5, "frame \(frame): under the sheet")
            }
            #expect(
                shown.width <= previous.width + Self.subPixel,
                "frame \(frame): the width grew on the way in, \(previous.width) → \(shown.width) at \(top) (rest \(rest))"
            )
            let step = max(
                abs(shown.minX - previous.minX), abs(shown.minY - previous.minY),
                abs(shown.maxX - previous.maxX), abs(shown.maxY - previous.maxY)
            )
            // The gap opens over the first tenth of the travel: one frame of
            // a quick sheet may carry it whole.
            let opening = Self.height - previousTop < CommentsSheetFollow.gapOpensOver * (Self.height - rest) ? Self.gap : 0
            #expect(
                step <= abs(previousTop - top) + opening + 2,
                "frame \(frame): a step of \(step) pt for the sheet's \(previousTop - top)"
            )
            previous = shown
            previousTop = top
        }
        #expect(cell.commentsSheetPose.debugCommentsSheetInterfaceAlpha < 0.001, "the interface still showed at rest")
    }

    /// ⚠️ THE CLOSE DRAWS WHAT THE OPENING DREW AT EACH HEIGHT, with no clock
    /// (`CommentsSheetLanding` fed the sheet's share alone): full width only
    /// as the sheet goes, the interface fully back by then — the old way back
    /// stood near full width with the sheet at mid-screen, then landed after
    /// it.
    @Test(arguments: [10, 26], CommentsSheetFollowTests.shapes)
    func theCloseDrawsWhatTheOpeningDrewAtEachHeight(frames: Int, aspect: CGSize) throws {
        let (cell, window) = makeCell(aspect: aspect)
        defer { window.isHidden = true }
        let rest = Self.rest(for: aspect, cell: cell)
        let resting = try #require(cell.commentsSheetPose.commentsSheetRestingPictureFrame)
        _ = Self.draw(cell, sheetTop: rest, rest: rest)
        let region = CGRect(x: Self.margin, y: 0, width: Self.width - 2 * Self.margin, height: rest - Self.gap)
        let from = CommentsSheetPose(progress: 1, region: region, out: 0, towardsPreview: 0, interface: 1)
        var landing = CommentsSheetLanding(from: from, start: 0)
        var previous = try #require(cell.commentsSheetPose.commentsSheetPictureFrame)
        for frame in 1...frames {
            let top = Self.sheetTop(frame, of: frames, rest: rest, rising: false)
            let share = CommentsSheetFollow.progress(sheetTop: top, screenHeight: Self.height, restTop: rest, gap: Self.gap)
            let pose = landing.advance(to: CFTimeInterval(frame) / 60, sheetRemaining: share, sheetHasGone: false)
            cell.commentsSheetPose.setCommentsSheetLayout(pose, sheetCornerRadius: 38, previewCornerRadius: 20)
            let closing = try #require(cell.commentsSheetPose.commentsSheetPictureFrame)
            #expect(
                closing.width >= previous.width - Self.subPixel,
                "frame \(frame): the width shrank on the way out, \(previous.width) → \(closing.width) at \(top)"
            )
            if top < Self.height - 1 {
                #expect(closing.width < resting.width - 0.5, "frame \(frame): full width with the sheet at \(top)")
            }
            // The opening's frame at the same height.
            let (twin, twinWindow) = makeCell(aspect: aspect)
            let opening = try #require(Self.draw(twin, sheetTop: top, rest: rest))
            twinWindow.isHidden = true
            #expect(
                abs(opening.minX - closing.minX) < 0.5 && abs(opening.minY - closing.minY) < 0.5
                    && abs(opening.width - closing.width) < 0.5 && abs(opening.height - closing.height) < 0.5,
                "frame \(frame): the close drew \(closing), the opening \(opening) at \(top)"
            )
            previous = closing
        }
        #expect(landing.hasLanded, "the media had not landed as the sheet left")
        #expect(cell.commentsSheetPose.debugCommentsSheetInterfaceAlpha == 1, "the interface was not back as the sheet left")
    }
}
