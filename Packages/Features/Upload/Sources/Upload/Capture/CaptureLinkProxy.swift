import UIKit

/// Holds the ring's display link weakly, the `RevealLinkProxy` shape — a link
/// holds its target strongly and the run loop holds the link.
@MainActor
final class CaptureLinkProxy: NSObject {
    var onTick: (() -> Void)?
    private var link: CADisplayLink?

    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// ⚠️ **STOPPED THE MOMENT RECORDING ENDS** — `RevealDriver`'s rule: a link
    /// left running is a callback at screen rate for the life of the screen.
    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func tick() { onTick?() }
}
