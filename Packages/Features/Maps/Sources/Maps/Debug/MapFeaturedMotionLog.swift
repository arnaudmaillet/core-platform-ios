#if DEBUG
import LaunchArguments
import QuartzCore
import UIKit

/// `-map-icon-hud-log`: the grown marker's size on screen, every frame of a
/// move (#2610), read off the presentation layer — the curve the viewer sees,
/// for checking that the anticipation and the spring meet without a kink.
/// One `MAPGROW card=… t=… w=… h=…` line a frame, for about a second, per
/// card (a swap moves two at once).
@MainActor
final class MapFeaturedMotionLog {
    private static var current: [ObjectIdentifier: MapFeaturedMotionLog] = [:]

    private weak var card: UIView?
    private var link: CADisplayLink?
    private var start: CFTimeInterval = 0

    static func follow(_ card: UIView) {
        guard LaunchArgument.mapIconHudLog.isPassed() else { return }
        let key = ObjectIdentifier(card)
        current[key]?.link?.invalidate()
        let log = MapFeaturedMotionLog()
        log.card = card
        log.start = CACurrentMediaTime()
        let link = CADisplayLink(target: log, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        log.link = link
        current[key] = log
    }

    @objc private func step() {
        let elapsed = CACurrentMediaTime() - start
        guard let card, elapsed < 1.2 else {
            link?.invalidate()
            link = nil
            if let card { Self.current[ObjectIdentifier(card)] = nil }
            return
        }
        let size = (card.layer.presentation() ?? card.layer).bounds.size
        let tag = String(UInt(bitPattern: ObjectIdentifier(card).hashValue) % 10_000)
        print(String(format: "MAPGROW card=%@ t=%.3f w=%.1f h=%.1f", tag, elapsed, size.width, size.height))
    }
}
#endif
