#if DEBUG
import LaunchArguments
import UIKit

/// Samples a leg's PRESENTATION values every frame, for the one question a
/// completion handler cannot answer.
///
/// ⚠️ Reading `layer.presentation()` when the transition completes proves
/// nothing: the animation has just been removed, so presentation returns the
/// model value and always equals the target. The question — does the window
/// travel all the way, or is it cut off and the row swapped in — is about the
/// frames BEFORE that, and only a display link sees them.
///
/// ⚠️ WHAT IS DRAWN, NOT ONLY WHAT IS FRAMED (#2653). The window is the host's
/// mask, and the landing's bounce scales the HOST, so the mask's frame alone
/// leaves the bounce out. With `scaledBy` the rect is the tracked frame seen
/// through that view's presented transform (`RevealLanding.drawn`), and `s=`
/// is that transform's scale on each axis: equal, or the bounce is not
/// uniform. Width and height are both printed, because a squash is one axis
/// against the other.
///
/// Prints one line per sample under `-text-reveal-log`, then a verdict: how far
/// short of the target the last sampled frame was.
/// `dev/reveal-landing-2653/landing.py` reads the lines.
@MainActor
final class RevealTrajectoryProbe {
    private var link: CADisplayLink?
    private weak var tracked: UIView?
    private weak var host: UIView?
    private let target: CGRect
    private let leg: String
    private let start = CACurrentMediaTime()
    private var samples: [(t: CFTimeInterval, rect: CGRect, scale: CGPoint)] = []

    static func begin(
        _ leg: String, tracking view: UIView, scaledBy host: UIView? = nil, to target: CGRect
    ) -> RevealTrajectoryProbe? {
        guard LaunchArgument.textRevealLog.isPassed() else { return nil }
        return RevealTrajectoryProbe(leg: leg, tracked: view, host: host, target: target)
    }

    private init(leg: String, tracked: UIView, host: UIView?, target: CGRect) {
        self.leg = leg
        self.tracked = tracked
        self.host = host
        self.target = target
        let link = CADisplayLink(target: self, selector: #selector(sample))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func sample() {
        guard let frame = tracked?.layer.presentation()?.frame else { return }
        let hostLayer = host.map { $0.layer.presentation() ?? $0.layer }
        let rect = hostLayer.map { RevealLanding.drawn(frame, through: $0) } ?? frame
        let scale = hostLayer.map { RevealLanding.scale(of: $0.affineTransform()) } ?? CGPoint(x: 1, y: 1)
        samples.append((CACurrentMediaTime() - start, rect, scale))
    }

    /// Call from the leg's completion, BEFORE anything is torn down.
    func finish() {
        link?.invalidate()
        link = nil
        guard let last = samples.last else {
            print("[text-reveal] \(leg) trajectory: no samples")
            return
        }
        print(String(format: "[text-reveal] %@ target x=%.1f y=%.1f w=%.2f h=%.2f",
                     leg, target.minX, target.minY, target.width, target.height))
        for (index, sample) in samples.enumerated() {
            print(String(format: "[text-reveal] %@ f%03d t=%.3f x=%.1f y=%.1f w=%.2f h=%.2f s=%.4f,%.4f",
                         leg, index, sample.t, sample.rect.minX, sample.rect.minY,
                         sample.rect.width, sample.rect.height, sample.scale.x, sample.scale.y))
        }
        print(String(format: "[text-reveal] %@ trajectory ended %.1fpt short in y,"
                     + " %.1fpt short in height, over %d frames",
                     leg, last.rect.minY - target.minY,
                     last.rect.height - target.height, samples.count))
    }
}
#endif
