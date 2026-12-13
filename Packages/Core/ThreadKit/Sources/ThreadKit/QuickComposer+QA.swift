#if DEBUG
import LaunchArguments
import UIKit

// The quick composer's capture hooks (#2913): the states a finger reaches —
// a one-line draft, a long one folded into the bubble, the bubble tapped —
// and a white picture under the dim, #2760's legibility measure. Taps and
// typing cannot be scripted on the simulator.
extension QuickComposer {
    /// The long draft the demos fold on: three lines whatever the width.
    static let demoLongDraft = "So good, the light\nat the end is unreal\nand I watched it twice"

    /// `-quick-composer-white-frame` and `-quick-composer-demo <state>`, once
    /// the composer is up.
    func runDemoIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        if LaunchArgument.quickComposerWhiteFrame.isPassed(in: arguments), host.viewWithTag(Self.whiteFrameTag) == nil {
            let white = UIView(frame: host.bounds)
            white.tag = Self.whiteFrameTag
            white.backgroundColor = .white
            white.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            white.isUserInteractionEnabled = false
            host.insertSubview(white, belowSubview: dim)
        }
        guard let state = LaunchArgument.quickComposerDemo.value(in: arguments) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, isPresented else { return }
            // A hardware keyboard raises no keys: the composer stands as if
            // they had, so the dim and the look are the ones on a device.
            if !isKeyboardUp { debugKeys(up: true) }
            switch state {
            case "line": bar.draftText = "So good"
            case "fold", "peek": bar.draftText = Self.demoLongDraft
            default: break
            }
            guard state == "peek" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.debugTapBubble() }
        }
    }

    private static let whiteFrameTag = 2913
}
#endif
