#if DEBUG
import LaunchArguments
import UIKit

/// The sizes UIKit gives the bar's bubbles, and the access notice's beside them,
/// on stderr behind `-upload-log-sheet`.
@MainActor
enum MediaPickerBubbleProbe {
    /// ⚠️ **ASK UIKIT, DO NOT MEASURE PIXELS.** Matching the notice to the bar's
    /// bubbles needs two numbers UIKit owns and the repo never writes down — bar
    /// items are system-laid-out. Four attempts to read them off a screenshot all
    /// failed for the same structural reason: a white pill on a white sheet has
    /// no usable contrast, and the notice is translucent glass over coloured
    /// tiles. The last run returned a height that moved between 37.7pt and 28.0pt
    /// depending on the threshold — a number that depends on the threshold is not
    /// a measurement. The view hierarchy answers exactly.
    static func log(bar: UINavigationBar?, notice: MediaAccessNoticeView, in view: UIView) {
        guard LaunchArgument.uploadLogSheet.isPassed(), let bar else { return }
        // ⚠️ **THE LAYOUT PASS BELONGS INSIDE THE GUARD, NOT BEFORE IT.** These
        // two lines first sat in `viewDidAppear`, which forced two layout passes
        // on every appearance of this screen in every DEBUG build — a permanent
        // cost for an occasional instrument. They cannot simply be dropped
        // either: without them the frames below read zero, and a probe that
        // reports zero is indistinguishable from a probe that never ran.
        view.layoutIfNeeded()
        bar.layoutIfNeeded()

        // ⚠️ **THE FIRST CUT FOUND THE LABEL'S WRAPPER, NOT THE CAPSULE.** It
        // took "the view whose child is a label" and reported `leading=0
        // trailing=0` — a label filling its parent edge to edge, which is
        // precisely what a bubble is NOT. The plausibility guard passed anyway,
        // because a wrong number can sit comfortably inside a plausible range.
        // So do not guess which ancestor is the capsule: print the chain and let
        // the one that is genuinely larger than its label identify itself.
        func walk(_ view: UIView) {
            for child in view.subviews {
                if let label = child as? UILabel, let text = label.text, !text.isEmpty {
                    var chain: [String] = []
                    var node: UIView? = label
                    var depth = 0
                    while let current = node, current !== bar, depth < 5 {
                        let kind = String(describing: type(of: current))
                        chain.append(String(
                            format: "%@ %.1fx%.1f", kind, current.bounds.width, current.bounds.height
                        ))
                        node = current.superview
                        depth += 1
                    }
                    write("[bubble] bar \"\(text)\" chain: " + chain.joined(separator: " < "))
                }
                walk(child)
            }
        }
        walk(bar)

        // The notice, measured the same way: its own box, and where its label
        // sits inside it. Comparing heights without comparing the padding would
        // answer half the question.
        let pill = notice.bounds
        let inner = notice.debugLabelFrame
        write(
            "[bubble] notice box=\(pill.width)x\(pill.height)"
            + " label=\(inner.minX),\(inner.minY) \(inner.width)x\(inner.height)"
            + " leading=\(inner.minX) top=\(inner.minY)"
            + " bottom=\(pill.height - inner.maxY) hidden=\(notice.isHidden)"
        )
    }

    private static func write(_ line: String) {
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}
#endif
