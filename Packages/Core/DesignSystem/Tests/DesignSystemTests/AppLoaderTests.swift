import CoreGraphics
import Testing
import UIKit
@testable import DesignSystem

/// The branded loader (#1329, #1795): three pills rippling as a continuous
/// wave — its geometry, the one function of time the pull and the loop both
/// read, the hand-off between them, and the view's lifecycle rules.
@MainActor
struct AppLoaderTests {
    private typealias Geometry = AppLoaderGeometry
    private typealias Timeline = AppLoaderTimeline

    // MARK: - Geometry

    /// Three pills and two gaps of 0.3 × a pill span the square; a dot is a
    /// circle, the peak 2.5 × the width, all centred.
    @Test(arguments: [CGFloat(20), 37])
    func threePillsSpanTheSquare(_ side: CGFloat) {
        let width = Geometry.pillWidth(side: side)
        #expect(abs(3 * width + 2 * 0.3 * width - side) < 0.001)
        let dot = Geometry.pillFrame(0, height: 0, side: side)
        #expect(abs(dot.height - width) < 0.001, "a dot is not a circle")
        let peak = Geometry.pillFrame(2, height: 1, side: side)
        #expect(abs(peak.height - 2.5 * width) < 0.001)
        #expect(abs(peak.maxX - side) < 0.001, "the last pill does not end at the square's edge")
        #expect(abs(peak.midY - side / 2) < 0.001, "the pill is not centred")
        #expect(peak.height <= side, "the peak leaves the square")
    }

    // MARK: - The wave

    /// One continuous cosine with a 1.2 s period: a dot at 0, the peak at
    /// half the period, a dot again, never a hold.
    @Test func theWaveIsAContinuousCosine() {
        #expect(Timeline.period == 1.2)
        #expect(Timeline.wave(at: 0) == 0)
        #expect(abs(Timeline.wave(at: 0.6) - 1) < 0.000_001)
        #expect(abs(Timeline.wave(at: 1.2)) < 0.000_001)
        #expect(abs(Timeline.wave(at: 0.3) - 0.5) < 0.000_001)
        // No plateau: the height changes between any two nearby times
        // except at the very turn of the cosine.
        for step in 1..<119 where step != 60 {
            let t = Double(step) / 100
            #expect(Timeline.wave(at: t) != Timeline.wave(at: t + 0.01), "the wave holds at \(t)")
        }
    }

    /// Each pill runs a sixth of a cycle behind the one before it.
    @Test func eachPillRunsASixthBehind() {
        #expect(abs(Timeline.stagger - Timeline.period / 6) < 0.000_001)
        for t in stride(from: 0.4, through: 3, by: 0.1) {
            #expect(abs(Timeline.height(pill: 1, at: t) - Timeline.height(pill: 0, at: t - 0.2)) < 0.000_001)
            #expect(abs(Timeline.height(pill: 2, at: t) - Timeline.height(pill: 1, at: t - 0.2)) < 0.000_001)
        }
    }

    /// The lead is its pill, 0.1 s ahead, once the wave is under way.
    @Test func theLeadRunsAheadOfItsPill() {
        for t in stride(from: 0.5, through: 3, by: 0.1) {
            for pill in 0..<3 {
                #expect(abs(Timeline.leadHeight(pill: pill, at: t) - Timeline.height(pill: pill, at: t + 0.1)) < 0.000_001)
            }
        }
    }

    // MARK: - The pull

    /// Pull 0 is three dots, and their leads too.
    @Test func pullZeroIsThreeDots() {
        let frame = Timeline.pull(0)
        #expect(frame.heights == [0, 0, 0])
        #expect(frame.leadHeights == [0, 0, 0])
    }

    /// Scrubbable both ways: the same progress always gives the same frame,
    /// and neighbouring progresses give neighbouring frames.
    @Test func thePullIsContinuousAndReversible() {
        var previous = Timeline.pull(0)
        for step in 1...200 {
            let progress = CGFloat(step) / 200
            let frame = Timeline.pull(progress)
            #expect(frame == Timeline.pull(progress))
            for (a, b) in zip(frame.heights + frame.leadHeights, previous.heights + previous.leadHeights) {
                #expect(abs(a - b) < 0.05, "the pull jumped at \(progress)")
            }
            previous = frame
        }
        #expect(Timeline.pullTime(1) == Timeline.period, "a full pull is not one cycle")
    }

    /// A pill stays a dot until its own time starts.
    @Test func eachPillWaitsForItsOwnStart() {
        #expect(Timeline.height(pill: 1, at: 0.19) == 0)
        #expect(Timeline.height(pill: 2, at: 0.39) == 0)
        #expect(Timeline.height(pill: 2, at: 0.41) > 0)
    }

    // MARK: - The loop

    /// The loop repeats one cycle with no seam, and stands where the pull
    /// left it: the cycle time of each pill at `t` gives the pull's height.
    @Test(arguments: [CGFloat(0), 0.15, 0.4, 0.7, 1])
    func theLoopTakesOverWhereThePullLeftIt(_ progress: CGFloat) {
        let samples = Timeline.cycleSamples()
        #expect(samples.first == samples.last, "the cycle has a seam")
        let t = Timeline.pullTime(progress)
        for pill in 0..<3 {
            let own = Timeline.cycleTime(pill: pill, at: t)
            let loop = own < 0 ? 0 : Timeline.wave(at: own)
            #expect(abs(loop - Timeline.height(pill: pill, at: t)) < 0.000_001, "pill \(pill) jumps at \(progress)")
        }
    }

    // MARK: - The view

    private func loader(reducesMotion: Bool = false) -> (AppLoaderView, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let view = AppLoaderView(size: .large)
        view.reducesMotion = { reducesMotion }
        window.addSubview(view)
        window.isHidden = false
        view.layoutIfNeeded()
        return (view, window)
    }

    /// Hidden when stopped, shown while pulled or loading, like the stock spinner.
    @Test func itHidesWhenStopped() {
        let (view, window) = loader()
        defer { window.isHidden = true }
        #expect(view.isHidden)
        view.setProgress(0.4)
        #expect(!view.isHidden)
        view.setProgress(0)
        #expect(view.isHidden)
        view.startAnimating()
        #expect(!view.isHidden && view.isAnimating)
        view.hidesWhenStopped = false
        #expect(!view.isHidden)
    }

    /// The pull draws its frame; released, the wave loops on from there.
    @Test func aPullDrawsItsFrameAndTheLoopRunsOnFromIt() {
        let (view, window) = loader()
        defer { window.isHidden = true }
        view.setProgress(0.5)
        #expect(isClose(view.debugModelFrame, Timeline.pull(0.5)), "the pull did not draw its frame")
        view.startAnimating()
        #expect(view.debugIsLooping)
        #expect(view.debugAnimationCount == 6, "one loop per pill and lead")
        #expect(isClose(view.debugModelFrame, Timeline.pull(0.5), tolerance: 0.05), "the loop jumped from the pull")
        view.setProgress(0.1)
        #expect(view.debugIsLooping, "a pull scrubbed a loading loader")
        view.stopAnimating()
        #expect(!view.isAnimating && view.debugIsExiting)
    }

    /// ⚠️ DONE, IT FADES WHERE IT IS (the owner, 2026-10-17): the wave keeps
    /// running under the fade.
    @Test func doneFadesThePillsWhereTheyAre() {
        let (view, window) = loader()
        defer { window.isHidden = true }
        view.startAnimating()
        let loops = view.debugAnimationCount
        view.stopAnimating()
        #expect(view.debugIsExiting)
        #expect(view.debugAnimationCount > loops, "the wave stopped instead of fading on")
    }

    /// ⚠️ #580: nothing animates off-window, and the loop comes back with it.
    @Test func itStopsOffWindow() {
        let (view, window) = loader()
        defer { window.isHidden = true }
        view.startAnimating()
        #expect(view.debugAnimationCount > 0)
        view.removeFromSuperview()
        #expect(view.debugAnimationCount == 0, "the loop kept running off-window")
        window.addSubview(view)
        #expect(view.debugAnimationCount > 0, "the loop did not come back")
    }

    /// Reduce Motion: no wave — three dots fading in with the pull, pulsing
    /// while loading.
    @Test func reducedMotionIsThreeStillDots() {
        let (view, window) = loader(reducesMotion: true)
        defer { window.isHidden = true }
        view.setProgress(0.9)
        #expect(isClose(view.debugModelFrame, Timeline.pull(0)), "a reduced-motion pull waved")
        #expect(abs(view.debugOpacity - 0.9) < 0.001)
        view.startAnimating()
        #expect(isClose(view.debugModelFrame, Timeline.pull(0)), "a reduced-motion loader waved")
        #expect(view.debugAnimationCount == 1, "the dots do not pulse")
    }

    /// The primary in three steps (#2340, the owner 2026-11-12): one opaque
    /// colour per pill, the primary first, then the same hue less saturated
    /// at each step, in both appearances.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func thePillsWearThePrimaryInThreeSteps(_ style: UIUserInterfaceStyle) {
        let (view, window) = loader()
        defer { window.isHidden = true }
        view.traitOverrides.userInterfaceStyle = style
        view.layoutIfNeeded()
        let theme = BrandTheme.current
        let drawn = view.debugPillColors.map(Self.rgba)
        #expect(drawn.map(\.hex) == theme.loaderSteps)
        #expect(drawn.map(\.hex) == [0xFF4A8D, 0xFF80AF, 0xFFA3C5], "not the primary's three steps")
        #expect(drawn.first?.hex == theme.primary.light, "the left pill is not the primary")
        #expect(drawn.allSatisfy { $0.alpha > 0.99 }, "a pill is not opaque")
        #expect(view.debugPillOpacity == 1)
        // One hue, each step less saturated than the one before, never grey.
        let hsb = drawn.map { Self.hsb($0.hex) }
        for (a, b) in zip(hsb, hsb.dropFirst()) {
            #expect(abs(a.hue - b.hue) < 0.005, "the steps leave the primary's hue")
            #expect(b.saturation < a.saturation, "a step is not less saturated than the one before")
            #expect(b.brightness > 0.99)
        }
        #expect((hsb.last?.saturation ?? 0) > 0.35, "the last step reads as a grey")
    }

    /// The leads: each its pill's colour, at their lower opacity.
    @Test func eachLeadWearsItsPillsColourAtItsShare() {
        let (view, window) = loader()
        defer { window.isHidden = true }
        #expect(view.debugLeadOpacity == Palette.loaderLeadOpacity)
        #expect(Palette.loaderLeadOpacity < 1)
        #expect(view.debugLeadColors.map(Self.rgba).map(\.hex) == view.debugPillColors.map(Self.rgba).map(\.hex))
        #expect(view.debugLeadColors.count == AppLoaderGeometry.pillCount)
    }

    /// Reduce Motion's three dots are the same pills: the same three
    /// colours.
    @Test func reducedMotionsDotsWearTheThreeSteps() {
        let (view, window) = loader(reducesMotion: true)
        defer { window.isHidden = true }
        view.startAnimating()
        #expect(view.debugPillColors.map(Self.rgba).map(\.hex) == BrandTheme.current.loaderSteps)
    }

    /// Increased Contrast: the three pills in the primary's IC value, opaque
    /// — `C4084E` in the light, `FF5795` in the dark.
    @Test(arguments: [(UIUserInterfaceStyle.light, UInt32(0xC4084E)), (UIUserInterfaceStyle.dark, UInt32(0xFF5795))])
    func increasedContrastTakesThePrimarysValue(_ style: UIUserInterfaceStyle, _ expected: UInt32) {
        let (view, window) = loader()
        defer { window.isHidden = true }
        view.traitOverrides.userInterfaceStyle = style
        view.traitOverrides.accessibilityContrast = .high
        view.layoutIfNeeded()
        let theme = BrandTheme.current
        let stops = view.debugPillColors.map(Self.rgba)
        #expect(stops.map(\.hex) == Array(repeating: expected, count: 3))
        #expect(expected == (style == .dark ? theme.primary.darkIC : theme.primary.lightIC))
        #expect(stops.allSatisfy { $0.alpha > 0.99 }, "not opaque")
        let page: UInt32 = style == .dark ? 0x000000 : 0xF2F2F7
        #expect(Self.contrast(expected, page) >= 3, "\(Self.contrast(expected, page)):1 on the page")
        #expect(view.debugLeadColors.map(Self.rgba).map(\.hex) == stops.map(\.hex))
    }

    private static func hsb(_ hex: UInt32) -> (hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(
            red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        ).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }

    private static func rgba(_ color: CGColor) -> (hex: UInt32, alpha: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(cgColor: color).getRed(&r, green: &g, blue: &b, alpha: &a)
        let hex = UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
        return (hex, Double(a))
    }

    private static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func channel(_ value: UInt32) -> Double {
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        func luminance(_ hex: UInt32) -> Double {
            0.2126 * channel((hex >> 16) & 0xFF) + 0.7152 * channel((hex >> 8) & 0xFF) + 0.0722 * channel(hex & 0xFF)
        }
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    // MARK: - Pull-to-refresh (#1329 slice 2)

    /// The pull draws the mark out; release plays it on from there; the end
    /// fades it. The indicator is the loader's only driver.
    @Test func thePullToRefreshDrivesTheLoader() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let indicator = HeroPullToRefreshView(frame: CGRect(x: 0, y: 0, width: 200, height: 60))
        window.addSubview(indicator)
        window.isHidden = false
        defer { window.isHidden = true }
        let loader = indicator.debugLoader
        indicator.minimumShown = 0
        loader.reducesMotion = { false }

        indicator.setPull(PullRefreshRule.pulled(forProgress: 0.5), isTracking: true)
        #expect(!loader.isHidden)
        #expect(isClose(loader.debugModelFrame, AppLoaderTimeline.pull(0.5)), "the pull did not draw its frame")

        indicator.setPull(HeroPullToRefreshView.threshold * 2, isTracking: true)
        indicator.beginRefreshing()
        #expect(loader.isAnimating && loader.debugIsLooping, "a full pull did not play on from where it was")

        indicator.endRefreshing()
        #expect(!loader.isAnimating && loader.debugIsExiting)
    }

    /// The plain lists' refresh control (#1329 slice 3): the stock spinner
    /// tinted away, the loader following the list's pull, turning when the
    /// control refreshes and closing when it ends.
    @Test func theRefreshControlDrawsTheLoader() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 2000)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let control = AppRefreshControl()
        list.refreshControl = control
        let loader = control.debugLoader
        control.minimumShown = 0
        loader.reducesMotion = { false }

        #expect(control.tintColor == .clear, "the stock spinner still draws")
        #expect(loader.isHidden)
        list.contentOffset.y = -list.adjustedContentInset.top - PullRefreshRule.pulled(forProgress: 0.5)
        // Under a finger: a bounce, the finger up, never fills the ring (#2686).
        control.debugFollow(list, isTracking: true)
        #expect(!loader.isHidden, "the pull did not draw the mark")

        control.beginRefreshing()
        #expect(loader.isAnimating)
        control.endRefreshing()
        #expect(!loader.isAnimating)
    }

    /// ⚠️ THE LOADER TURNS AT LEAST ITS MINIMUM (#1901): the inbox reloads
    /// from memory and ended its loader within a frame of the pull. An end
    /// asked earlier waits for the minimum; one asked later ends at once.
    @Test func aRefreshEndsNoSoonerThanItsMinimum() async {
        // ⚠️ THE WINDOW IS SHOWN ONLY FOR THE SYNCHRONOUS PART. A refresh
        // control refreshes only in a window, but one left VISIBLE across the
        // sleeps below was taken by the toast suites, running meanwhile, as the
        // one to present from (their sheet never came).
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 2000)
        window.addSubview(list)
        let control = AppRefreshControl()
        list.refreshControl = control
        control.minimumShown = 0.2

        window.isHidden = false
        control.beginRefreshing()
        control.endRefreshing()
        #expect(control.isRefreshing, "the loader ended before its minimum")
        window.isHidden = true
        try? await Task.sleep(for: .milliseconds(600))
        #expect(!control.isRefreshing, "the loader never ended")

        let indicator = HeroPullToRefreshView(frame: CGRect(x: 0, y: 0, width: 200, height: 60))
        indicator.minimumShown = 0.2
        indicator.beginRefreshing()
        indicator.endRefreshing()
        #expect(indicator.debugIsRefreshing, "the hero loader ended before its minimum")
        try? await Task.sleep(for: .milliseconds(600))
        #expect(!indicator.debugIsRefreshing, "the hero loader never ended")
    }

    /// ⚠️ NOT REFRESHING, NOTHING TO END (#2097): an end asked with no
    /// refresh under way — For You ends its controls after every page —
    /// never reaches UIKit's own, whose offset write (`_endRefreshingAnimated:`
    /// → `_stopScrollingNotify:`) cut a fast fling dead at each page landing,
    /// measured on the simulator with `-scroll-stop-trace`. A refresh that
    /// did start still ends through it, folding the list back.
    @Test func anEndWithNoRefreshNeverReachesUIKits() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 4000)
        window.addSubview(list)
        let control = AppRefreshControl()
        control.minimumShown = 0
        list.refreshControl = control
        window.isHidden = false
        defer { window.isHidden = true }
        list.contentOffset = CGPoint(x: 0, y: 1200)
        control.endRefreshing()
        control.endRefreshing()
        #expect(control.debugEndsPassedToUIKit == 0, "an end with no refresh reached UIKit's")
        #expect(list.contentOffset.y == 1200)
        control.beginRefreshing()
        control.endRefreshing()
        #expect(control.debugEndsPassedToUIKit == 1, "a refresh's end never reached UIKit's")
        #expect(!control.isRefreshing)
    }

    /// After a refresh, the list folding back is not a pull (#1400): once
    /// the ring's fade is over, nothing shows again until the list is at
    /// rest — or a finger pulls anew.
    @Test func theFoldBackAfterARefreshDrawsNothing() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let indicator = HeroPullToRefreshView(frame: CGRect(x: 0, y: 0, width: 200, height: 60))
        window.addSubview(indicator)
        window.isHidden = false
        defer { window.isHidden = true }
        let loader = indicator.debugLoader
        indicator.minimumShown = 0
        loader.reducesMotion = { false }
        indicator.setPull(HeroPullToRefreshView.threshold * 2, isTracking: true)
        indicator.beginRefreshing()
        indicator.endRefreshing()
        // The fade over (the loader back to rest), the list still closing.
        loader.stopAnimating(animated: false)
        for distance in stride(from: HeroPullToRefreshView.threshold, to: 0, by: -10) {
            indicator.setPull(distance)
            #expect(loader.isHidden, "the fold-back drew the loader at \(distance)")
        }
        // A new drag mid-fold-back scrubs again.
        indicator.setPull(PullRefreshRule.pulled(forProgress: 0.5), isTracking: true)
        #expect(!loader.isHidden, "a new pull drew nothing")
    }

    /// The same for the plain lists' control: the offset folding back after
    /// `endRefreshing` draws nothing; from rest, a pull draws again.
    @Test func theRefreshControlsFoldBackDrawsNothing() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        let list = UIScrollView(frame: window.bounds)
        list.contentSize = CGSize(width: 390, height: 2000)
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        let control = AppRefreshControl()
        list.refreshControl = control
        let loader = control.debugLoader
        control.minimumShown = 0
        loader.reducesMotion = { false }
        let top = list.adjustedContentInset.top
        control.beginRefreshing()
        control.endRefreshing()
        loader.stopAnimating(animated: false)
        for distance in stride(from: HeroPullToRefreshView.threshold, to: 0, by: -10) {
            list.contentOffset.y = -top - distance
            control.debugFollow(list)
            #expect(loader.isHidden, "the fold-back drew the loader at \(distance)")
        }
        list.contentOffset.y = -top
        control.debugFollow(list)
        list.contentOffset.y = -top - PullRefreshRule.pulled(forProgress: 0.5)
        control.debugFollow(list, isTracking: true)
        #expect(!loader.isHidden, "a pull from rest drew nothing")
    }

    /// Two frames within `tolerance` — the view's model reads back through
    /// layer heights in points.
    private func isClose(
        _ a: AppLoaderTimeline.Frame, _ b: AppLoaderTimeline.Frame, tolerance: CGFloat = 0.001
    ) -> Bool {
        guard a.heights.count == b.heights.count, a.leadHeights.count == b.leadHeights.count else { return false }
        for (lhs, rhs) in zip(a.heights + a.leadHeights, b.heights + b.leadHeights) where abs(lhs - rhs) >= tolerance {
            return false
        }
        return true
    }

}


/// The tick a pull gives as it crosses its threshold (#1354): once per
/// crossing, under a finger only.
@MainActor
struct PullThresholdFeedbackTests {
    @Test func ticksOncePerCrossingUnderAFinger() {
        let feedback = PullThresholdFeedback()
        #expect(!feedback.update(pulled: 60, threshold: 120, isTracking: true))
        #expect(feedback.update(pulled: 125, threshold: 120, isTracking: true), "crossing did not tick")
        #expect(!feedback.update(pulled: 160, threshold: 120, isTracking: true), "holding past it ticked again")
        #expect(!feedback.update(pulled: 100, threshold: 120, isTracking: true))
        #expect(feedback.update(pulled: 130, threshold: 120, isTracking: true), "a second crossing did not tick")
    }

    @Test func aDriftWithoutAFingerSaysNothing() {
        let feedback = PullThresholdFeedback()
        #expect(!feedback.update(pulled: 140, threshold: 120, isTracking: false), "a bounce-back ticked")
        #expect(!feedback.isArmed)
    }

    /// Both indicators wear it — through the shared trigger (#2235): the
    /// tick sounds as the finger's pull fires the refresh.
    @Test func bothRefreshIndicatorsTick() {
        let hero = HeroPullToRefreshView()
        hero.minimumShown = 0
        hero.setPull(10, isTracking: true)
        hero.setPull(HeroPullToRefreshView.threshold + 4, isTracking: true)
        #expect(hero.debugThresholdFeedback.isArmed)
        #expect(hero.debugIsRefreshing)
        hero.endRefreshing()
        hero.setPull(10, isTracking: true)
        #expect(!hero.debugThresholdFeedback.isArmed)

        let control = AppRefreshControl()
        #expect(!control.debugThresholdFeedback.isArmed)
    }
}
