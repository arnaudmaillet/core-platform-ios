import os
import CoreGraphics
import QuartzCore

/// The full-screen reader's page change, named stage by stage for
/// Instruments (#3052, part A): an `os_signpost` interval around each piece
/// of work a swipe sets off, so a Release trace taken on the device says
/// which one blocks the main thread when the next page arrives.
///
/// Subsystem `cn.wynn.core-platform-ios`, category `ReaderPageChange`: the
/// same pair MediaPlayback (`PlaybackSignposts`, the player's loan and its
/// first frame) and PostGrid (the bar's live backdrop) use, so the whole
/// page change reads as one lane of the os_signpost instrument.
///
/// ⚠️ CHEAP AND INERT IN RELEASE. `OSSignposter` checks whether a trace is
/// recording before it does anything; nothing here is `#if DEBUG`, because a
/// Debug build hitches on its own and is no measure (#3052). The stages only
/// wrap calls that were already there: no order, no timing, no behaviour
/// changes.
///
/// Read a trace with the issue's runbook: the `swipe settle` interval runs
/// from the finger's release to the landing; every stage nested in it, or in
/// the `viewport handover` when the next page passes half the screen, is a
/// candidate for the frozen frames.
@MainActor
enum SnapPageSignposts {
    static let signposter = OSSignposter(subsystem: "cn.wynn.core-platform-ios", category: "ReaderPageChange")

    /// One stage of a page change.
    enum Stage {
        /// `SnapFeedCell.configure` from the data source: a page built as it
        /// comes on.
        case configure
        /// The delegate's `willDisplay`: a page coming on screen.
        case willDisplay
        /// The delegate's `didEndDisplaying`: a page fully off, its player
        /// released.
        case endDisplaying
        /// UIKit's prefetch: the content and players warmed ahead.
        case prefetch
        /// The page passing half the screen: the picture, the sound, the
        /// toolbar and the author change hands (`updateViewportPlayback`).
        case viewportHandover
        /// The clip's start on the page that took the screen, or its pause on
        /// the one that lost it (`SnapPageClipStart.setOwnsViewport`).
        case viewportClip
        /// A hosted player resumed in place.
        case clipResume
        /// `VideoPlaybackController.play`, from its call to its return: the
        /// player bound to the page (resolution included, so it can span
        /// frames).
        case playerBind
        /// The carousel's neighbouring clips warmed.
        case carouselWarm
        /// The surface's first frame, and the card's framing for it.
        case firstFrame
        /// The bar's blurred mirror following the card (#3012): its still, its
        /// strip of pages, its live band switched on or off.
        case backdrop
        /// The sound following the picture (`refreshAudibleSurface`).
        case sound
        /// The toolbar redrawn for the page (`refreshTextPage`).
        case toolbar
        /// The settle's activation, whole (`apply`): everything below.
        case activation
        /// The page left resigning.
        case resign
        /// The landed page's `willBecomeActive`: its autoplay.
        case autoplay
        /// The warm window around the landed page: the lookahead.
        case lookahead
        /// The bars' chrome for the landed page (`updateBarChrome`).
        case chrome
        /// The comment ticker's queue for the landed page.
        case ticker
        /// The resting interface reconciled (text pages, the pager's lock).
        case restingInterface
        /// A media page's comments panel warmed at the settle.
        case commentsWarm

        var name: StaticString {
            switch self {
            case .configure: "configure"
            case .willDisplay: "will display"
            case .endDisplaying: "end displaying"
            case .prefetch: "prefetch"
            case .viewportHandover: "viewport handover"
            case .viewportClip: "viewport clip"
            case .clipResume: "clip resume"
            case .playerBind: "player bind"
            case .carouselWarm: "carousel warm"
            case .firstFrame: "first frame"
            case .backdrop: "bar backdrop"
            case .sound: "sound"
            case .toolbar: "toolbar"
            case .activation: "activation"
            case .resign: "resign"
            case .autoplay: "autoplay"
            case .lookahead: "lookahead"
            case .chrome: "chrome"
            case .ticker: "ticker"
            case .restingInterface: "resting interface"
            case .commentsWarm: "comments warm"
            }
        }
    }

    /// An interval under way, for a stage that ends in another call.
    struct Interval {
        fileprivate let name: StaticString
        fileprivate let state: OSSignpostIntervalState
    }

    /// `body`, inside its stage's interval.
    static func measure<T>(_ stage: Stage, _ body: () throws -> T) rethrows -> T {
        #if DEBUG
        let started = CACurrentMediaTime()
        defer { SnapSwipeTrace.stage(stage.name, since: started) }
        #endif
        guard signposter.isEnabled else { return try body() }
        let interval = begin(stage)
        defer { end(interval) }
        return try body()
    }

    /// Opens `stage`'s interval; nil when nothing records.
    static func begin(_ stage: Stage) -> Interval? {
        guard signposter.isEnabled else { return nil }
        let name = stage.name
        return Interval(name: name, state: signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    static func end(_ interval: Interval?) {
        guard let interval else { return }
        signposter.endInterval(interval.name, interval.state)
    }

    // MARK: - The swipe

    /// The swipe under way, from the finger's release to its landing.
    private static var settle: Interval?

    /// The finger let go of the pager at `velocity` (points per millisecond,
    /// as UIKit gives it): an event, and the `swipe settle` interval opens.
    static func released(velocity: CGFloat, fromPage page: Int) {
        guard signposter.isEnabled else { return }
        signposter.emitEvent("release", "v=\(Double(velocity), format: .fixed(precision: 2)) page=\(page)")
        end(settle)
        settle = Interval(name: "swipe settle", state: signposter.beginInterval("swipe settle", id: signposter.makeSignpostID()))
    }

    /// The swipe landed (UIKit's deceleration ended, or the sharp settle did).
    static func landed() {
        end(settle)
        settle = nil
    }
}
