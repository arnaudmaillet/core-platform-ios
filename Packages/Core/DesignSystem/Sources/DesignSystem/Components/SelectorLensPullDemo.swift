#if DEBUG
import LaunchArguments
import QuartzCore
import UIKit

/// `-lens-pull-demo` (#2905): the bar's give under a pulling finger, played
/// without one. The simulator's injected touches never drive UIKit's
/// interactive glass, so this holds the topmost selector lens on screen a
/// few seconds after launch and moves its bar the way the give does: an
/// additive, in-flight translation that only the presentation tree sees.
/// Down 6 pt, up 6 pt, then across and down, each held two seconds, then
/// released as the bar comes back. With `-lens-trace`, every frame says
/// where the lens draws its title against where the row draws it.
@MainActor
enum SelectorLensPullDemo {
    private final class Seen {
        weak var lens: SelectorLiquidLens?
        init(_ lens: SelectorLiquidLens) { self.lens = lens }
    }

    private static var seen: [Seen] = []
    private static var started = false
    private static let pulls = [CGSize(width: 0, height: 6), CGSize(width: 0, height: -6), CGSize(width: 10, height: 4)]

    /// Every lens that draws says so; the first call starts the clock.
    static func startIfAsked(_ lens: SelectorLiquidLens) {
        guard LaunchArgument.lensPullDemo.isPassed() else { return }
        if !seen.contains(where: { $0.lens === lens }) { seen.append(Seen(lens)) }
        guard !started else { return }
        started = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            // The topmost on screen: the bar's, when a header carries one too.
            let shown = seen.compactMap(\.lens).filter(isOnScreen)
            guard let lens = shown.min(by: { top(of: $0) < top(of: $1) }), let bar = lens.anchor else {
                print("[lens-demo] no selector on screen")
                return
            }
            for pull in pulls {
                print("[lens-demo] hold")
                lens.beginHold()
                try? await Task.sleep(for: .seconds(0.6))
                give(bar.layer, from: .zero, to: pull)
                print("[lens-demo] pulled \(pull.width),\(pull.height)")
                try? await Task.sleep(for: .seconds(2))
                // The release: the finger lets go and the bar comes back.
                lens.endHold()
                give(bar.layer, from: pull, to: .zero)
                print("[lens-demo] released")
                try? await Task.sleep(for: .seconds(1.5))
            }
            print("[lens-demo] done")
        }
    }

    private static func isOnScreen(_ lens: SelectorLiquidLens) -> Bool {
        guard let bar = lens.anchor, let window = bar.window, !bar.isHidden, bar.alpha > 0.01 else { return false }
        return window.bounds.intersects(bar.convert(bar.bounds, to: window))
    }

    private static func top(of lens: SelectorLiquidLens) -> CGFloat {
        guard let bar = lens.anchor else { return .greatestFiniteMagnitude }
        return bar.convert(bar.bounds, to: nil).minY
    }

    /// The give: an additive translation the model never sees, eased.
    private static func give(_ layer: CALayer, from: CGSize, to: CGSize) {
        let animation = CABasicAnimation(keyPath: "transform.translation")
        animation.isAdditive = true
        animation.fromValue = NSValue(cgSize: from)
        animation.toValue = NSValue(cgSize: to)
        animation.duration = 0.35
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "lens-pull-demo")
    }
}
#endif
