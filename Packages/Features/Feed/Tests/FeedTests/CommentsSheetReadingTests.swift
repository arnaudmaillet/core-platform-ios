import CoreGraphics
import DesignSystem
import Testing
@testable import Feed

/// WHAT THE COMMENTS SHEET'S MEDIA READS OFF THE SHEET (#3017), both ways,
/// as traced on the simulator (2026-12-18): the floating sheet's detent known
/// before the sheet moves, its top carried to the frame's display along the
/// app's curve, and the way back following every reading of a fast sheet.
struct CommentsSheetReadingTests {
    // MARK: - The floating sheet's detent, known before it moves

    /// The simulator's iPhone (440 × 956 pt, 34 pt of bottom safe area).
    private static let screen = CGSize(width: 440, height: 956)
    private static let bottomInset: CGFloat = 34

    /// Where a sheet floating as `floating` rests, its detent `resting`
    /// corrected by `correction`.
    private static func restingTop(
        of floating: CommentsSheetFloating, resting: CGFloat, correction: CGFloat
    ) -> CGFloat {
        floating.top(detent: resting + correction, bottomInset: bottomInset, screenHeight: screen.height)
    }

    /// Where the sheet's cap puts its top for a shape's `resting` height.
    private static func capTop(_ resting: CGFloat) -> CGFloat {
        screen.height - resting - bottomInset
    }

    /// ⚠️ KNOWN BEFORE THE SHEET MOVES (#3017): the first sheet's detent is
    /// the floating sheet's from the start — read in its first frames, the
    /// correction laid the sheet out again twice inside the opening, ~30 ms
    /// each, and the sheet climbed over a media that could not follow it.
    /// As traced: a 573.6 pt sheet rested at its cap once corrected by
    /// 14.57 pt, its frame (8, 348.3, 424, 599.7).
    @Test func theFirstSheetRestsAtItsCapWithNothingLeftToCorrect() throws {
        let floating = CommentsSheetFloating.iOS26(screenWidth: Self.screen.width)
        let resting: CGFloat = 573.6
        let correction = floating.correction(restingHeight: resting, bottomInset: Self.bottomInset)
        let top = Self.restingTop(of: floating, resting: resting, correction: correction)
        let off = top - Self.capTop(resting)
        #expect(abs(off) <= 0.5, "the first sheet rests \(off) pt off its cap")
        #expect(abs(correction - 14.57) < 0.2, "traced: 14.57 pt, computed \(correction)")
        let traced = try #require(
            CommentsSheetFloating(sheetFrame: CGRect(x: 8, y: 348.3, width: 424, height: 599.7), screen: Self.screen)
        )
        #expect(abs(traced.scale - floating.scale) < 0.001 && abs(traced.inset - floating.inset) < 0.01)
    }

    /// ONE GEOMETRY, EVERY SHAPE: read once, the floating sheet's correction
    /// holds for every height the shapes ask (#2195's catalogue spans ~420 to
    /// ~640 pt) — kept as one number, a correction found on one shape left
    /// the next a few points off its cap, corrected again in its opening.
    @Test func oneReadingOfTheFloatingSheetHoldsForEveryShape() throws {
        let read = try #require(
            CommentsSheetFloating(sheetFrame: CGRect(x: 8, y: 362.43, width: 424, height: 585.57), screen: Self.screen)
        )
        for resting: CGFloat in [420, 470, 520, 573.6, 600, 640] {
            let correction = read.correction(restingHeight: resting, bottomInset: Self.bottomInset)
            let off = Self.restingTop(of: read, resting: resting, correction: correction) - Self.capTop(resting)
            #expect(abs(off) <= 0.5, "a \(resting) pt sheet rests \(off) pt off its cap")
        }
    }

    /// A sheet that does not float needs nothing; a frame no floating sheet
    /// has is not read.
    @Test func aSheetThatDoesNotFloatNeedsNoCorrection() throws {
        let flush = try #require(
            CommentsSheetFloating(sheetFrame: CGRect(x: 0, y: 348.4, width: 440, height: 607.6), screen: Self.screen)
        )
        #expect(abs(flush.correction(restingHeight: 573.6, bottomInset: Self.bottomInset)) < 0.01)
        let narrow = CGRect(x: 100, y: 300, width: 240, height: 300)
        #expect(CommentsSheetFloating(sheetFrame: narrow, screen: Self.screen) == nil)
        #expect(CommentsSheetFloating(sheetFrame: .zero, screen: Self.screen) == nil)
    }

    // MARK: - The way back follows every reading of the sheet

    /// A reading: the sheet's top as drawn, where it goes, and its share.
    private struct Reading {
        let drawn: CGFloat
        let model: CGFloat
        let share: CGFloat
    }

    /// ⚠️ A FAST CLOSE IS FOLLOWED FRAME FOR FRAME (#3017): the sheet closed
    /// on the app's pace, as the simulator read it frame by frame — each
    /// frame's share is the media's. The old guard held 0.965 for three
    /// frames while the sheet fell from 631 to 854 pt, then jumped.
    @Test func aFastCloseIsFollowedFrameForFrame() {
        let readings = [
            Reading(drawn: 348.3, model: 956, share: 1), Reading(drawn: 363.1, model: 956, share: 0.965),
            Reading(drawn: 631.5, model: 956, share: 0.176), Reading(drawn: 775.6, model: 956, share: 0.117),
            Reading(drawn: 854.3, model: 956, share: 0.065), Reading(drawn: 899, model: 956, share: 0.036),
            Reading(drawn: 925.2, model: 956, share: 0.016), Reading(drawn: 940.8, model: 956, share: 0.004),
            Reading(drawn: 949.7, model: 956, share: 0),
        ]
        var reading = CommentsSheetShareReading()
        for (frame, read) in readings.enumerated() {
            let followed = reading.follow(read.share, drawnTop: read.drawn, modelTop: read.model)
            #expect(followed == read.share, "frame \(frame): media at \(followed ?? -1), sheet at \(read.share)")
        }
    }

    /// On UIKit's spring, a frame the main thread held steps the sheet past
    /// 0.3 of its way at once: still the sheet's, followed — the old guard
    /// left the media mid-way, the page's interface hidden, until the sheet
    /// had gone.
    @Test func aLongStepOfUIKitsSpringIsFollowed() {
        let shares: [CGFloat] = [1, 0.93, 0.55, 0.42, 0.33, 0.27, 0.21, 0.13, 0.05, 0.01, 0]
        var reading = CommentsSheetShareReading()
        for share in shares {
            let drawn = 956 - share * 607
            #expect(reading.follow(share, drawnTop: drawn, modelTop: 970.6) == share)
        }
    }

    /// The one known false reading — the presentation read on its model
    /// frame's end, far from where it was drawn — is held one frame, and
    /// one only: read there again, the sheet did go there.
    @Test func aReadingOnTheModelsEndFromAfarIsHeldOneFrame() {
        var reading = CommentsSheetShareReading()
        #expect(reading.follow(0.5, drawnTop: 650, modelTop: 956) == 0.5)
        #expect(reading.follow(0, drawnTop: 956, modelTop: 956) == 0.5, "the false reading was followed")
        #expect(reading.follow(0, drawnTop: 956, modelTop: 956) == 0, "a true arrival was held twice")
        // Arriving from near, the sheet's last frames are followed at once.
        var near = CommentsSheetShareReading()
        #expect(near.follow(0.02, drawnTop: 940, modelTop: 956) == 0.02)
        #expect(near.follow(0, drawnTop: 956, modelTop: 956) == 0)
    }

    // MARK: - The top when the frame is shown, on the app's pace

    /// A leg on the pace, read at uneven times — a frame the main thread
    /// held, as traced — each frame shown at the next display: the top drawn
    /// is where the sheet IS when the frame shows, within 2 pt, both ways.
    @Test(arguments: [(CGFloat(956), CGFloat(348.3), SheetPace.Leg.open), (348.3, 956, .close)])
    func onThePaceTheShownTopIsWhereTheSheetIsWhenTheFrameShows(from: CGFloat, to: CGFloat, leg: SheetPace.Leg) {
        let duration = SheetPace.duration(of: leg)
        let truth = { (time: CFTimeInterval) -> CGFloat in
            from + (to - from) * SheetPace.progress(atTime: CGFloat(min(1, max(0, time / duration))))
        }
        var prediction = CommentsSheetTopPrediction()
        let frame: CFTimeInterval = 1.0 / 60
        // Read late in each frame, one held 30 ms.
        let reads: [CFTimeInterval] = [0.003, 0.019, 0.05, 0.066, 0.083, 0.1, 0.116, 0.133, 0.15]
        for read in reads where read < duration {
            let shownAt = (read / frame).rounded(.up) * frame + frame
            let shown = prediction.shownTop(
                drawn: truth(read), model: to, readAt: read, shownAt: shownAt, pace: (from, duration)
            )
            #expect(abs(shown - truth(shownAt)) <= 2, "read at \(read): shown \(shown), the sheet at \(truth(shownAt))")
        }
    }

    /// Off the pace (UIKit's own legs), the top is carried on in a straight
    /// line from the last two readings, as before.
    @Test func offThePaceTheTopIsCarriedOnInAStraightLine() {
        var prediction = CommentsSheetTopPrediction()
        #expect(prediction.shownTop(drawn: 900, model: 348, readAt: 0, shownAt: 0.016, pace: nil) == 900)
        let shown = prediction.shownTop(drawn: 860, model: 348, readAt: 0.016, shownAt: 0.032, pace: nil)
        #expect(abs(shown - 820) < 0.01)
    }
}
