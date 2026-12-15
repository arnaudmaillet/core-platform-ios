import LaunchArguments
import UIKit

/// The arrival end's moving picture on a flight's card (#2926), for both
/// legs — `ZoomArrivalLiveMediaProviding`, carried out.
///
/// ## Which end, and where on the card
///
/// The flight asks only the end it LANDS ON: the source on a dismissal, the
/// destination on a present. The card's blend is the same channel on both
/// legs — 1 its own content (the source's), 0 the picture at the other end —
/// so the arrival's surface goes to the side of the blend that end is:
///
/// * a dismissal lands on the card's own content: `setZoomLandingLiveMedia`,
///   the blend's rising operand, under the departing page;
/// * a present lands on the page, the blend's other end: the card takes the
///   surface as its live media (`adoptZoomLiveMediaView`), drawn as the page
///   picture the blend comes up to — and the page's landing adopts that same
///   surface's player, as it adopts any card's live surface.
///
/// Never asked:
/// - on a present whose card already flies a player (a grid tile's own
///   clip): that card IS the arrival's clip, live from take-off;
/// - by a card that draws no blend (`zoomPresentedContentBlend` nil): the
///   arrival's picture rides the blend, and such a card would show it whole
///   from the first frame — a cut, not a fade.
///
/// ## The curve
///
/// While the card is in the air, the arrival end hears how far the picture
/// has crossed to it (`zoomArrivalDidCross`), read off the card's
/// presentation every frame, so whatever rides the picture — the two ends'
/// sounds — rides the same curve, held grabs and released springs alike.
@MainActor
final class ZoomArrivalLiveMedia: NSObject {
    private weak var card: (any ZoomFlightCard)?
    private weak var arrival: (any ZoomArrivalLiveMediaProviding)?
    private let presents: Bool
    private let started = CACurrentMediaTime()
    private var link: CADisplayLink?
    private var wasInWindow = false
    #if DEBUG
    private var lastLoggedStep = -1
    #endif

    /// How long a card may take to enter the window after it is built.
    static let windowGrace: CFTimeInterval = 1
    /// The longest a card follows its arrival: a grab held that long is
    /// still a grab, but a follower must end on its own.
    static let ceiling: CFTimeInterval = 60

    /// Asks the end `card`'s flight lands on for its live picture and puts it
    /// on the card. Returns whether one was installed.
    @discardableResult
    static func install(
        on card: any ZoomFlightCard, presents: Bool,
        source: any ZoomTransitionSource, destination: (any ZoomTransitionDestination)?
    ) -> Bool {
        let arrival: (any ZoomArrivalLiveMediaProviding)? = presents ? destination : source
        guard let arrival, card.zoomPresentedContentBlend != nil, !(presents && card.zoomLiveMediaSurface != nil),
              let surface = arrival.zoomArrivalLiveMediaSurface() else { return false }
        if presents {
            card.adoptZoomLiveMediaView(surface)
        } else {
            card.setZoomLandingLiveMedia(surface)
        }
        #if DEBUG
        if LaunchArgument.zoomLiveLog.isPassed() {
            print(String(format: "[zoom-live] %.3f arrival LIVE installed leg=%@", CACurrentMediaTime(),
                         presents ? "present" : "dismiss"))
        }
        #endif
        let follower = ZoomArrivalLiveMedia(card: card, arrival: arrival, presents: presents)
        follower.start()
        return true
    }

    private init(card: any ZoomFlightCard, arrival: any ZoomArrivalLiveMediaProviding, presents: Bool) {
        self.card = card
        self.arrival = arrival
        self.presents = presents
        super.init()
    }

    /// The share of the picture at the arrival end, from the card's blend.
    static func arrivalShare(blend: CGFloat, presents: Bool) -> CGFloat {
        let clamped = min(max(blend, 0), 1)
        return presents ? 1 - clamped : clamped
    }

    private func start() {
        // Retained by its own display link until it stops itself.
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() {
        guard let card, let arrival, CACurrentMediaTime() - started < Self.ceiling else { return stop() }
        guard card.window != nil else {
            // Not in the tree yet (the card is built before it is inserted),
            // or out of it: the flight is over.
            if wasInWindow || CACurrentMediaTime() - started > Self.windowGrace { stop() }
            return
        }
        wasInWindow = true
        guard let blend = card.zoomPresentedContentBlend else { return }
        let share = Self.arrivalShare(blend: blend, presents: presents)
        arrival.zoomArrivalDidCross(share)
        #if DEBUG
        let step = Int((share * 4).rounded(.down))
        if LaunchArgument.zoomLiveLog.isPassed(), step != lastLoggedStep {
            lastLoggedStep = step
            print(String(format: "[zoom-live] %.3f arrival crossed share=%.2f", CACurrentMediaTime(), share))
        }
        #endif
    }
}
