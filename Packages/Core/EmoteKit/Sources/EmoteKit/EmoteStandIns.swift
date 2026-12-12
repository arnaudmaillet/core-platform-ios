import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// WHAT A LABEL'S EMOTE SQUARES SHOW WHILE THE LABEL CANNOT BE SEEN (the
/// owner's device, 2026-12-12): a still of each emote, so the squares are
/// never empty in the frame the label comes into view.
///
/// An unseen label holds no player, no slot and no request
/// (`EmoteVisibility`, #1504), and nothing tells it when it comes into view
/// by a scroll: a feed page swiped in drew its caption's emotes as empty
/// squares until the monitor's next tick, a quarter of a second later
/// (`EmoteVisibilityMonitor.interval`). So the label lays its squares out
/// even unseen, each with the cheapest still there is:
/// - **the art's poster frame**, when the art is in memory (the feed warms
///   the next captions', `EmotePrefetch`) — the frame the emote rests on,
///   never a blank first one (`posterFrame`), held, so it costs no slot;
/// - **a still skeleton** otherwise — no shimmer, no request: nothing is
///   asked for a label nobody sees.
///
/// Seen, the label's players take the squares in the same pass and the
/// stills go (`removeAll`). Never the glyph (#1504).
@MainActor
final class EmoteStandIns {
    /// One square to hold: the mark's index, its emote, where, at which side.
    struct Place {
        let index: Int
        let emote: Emote
        let square: CGRect
        let side: Int
    }

    private struct StandIn {
        let key: String
        let view: UIView
        /// The art's still, not a skeleton.
        let isArt: Bool
    }

    private var placed: [Int: StandIn] = [:]

    /// How many squares hold a still. Tests.
    var count: Int { placed.count }
    /// How many hold the art's poster frame. Tests.
    var artCount: Int { placed.values.filter(\.isArt).count }

    /// Holds `places` in `host`, under everything else, and lets go of the
    /// squares no longer there. A skeleton is swapped for the art once the
    /// art is in memory.
    func place(_ places: [Place], motion: EmoteEngine.Motion, engine: EmoteEngine, in host: UIView) {
        var live = Set<Int>()
        // Placed outside any animation: a still framed inside a block flew
        // in from the label's corner.
        UIView.performWithoutAnimation {
            for place in places {
                live.insert(place.index)
                let key = "\(place.emote.id)@\(place.side)\(motion == .still ? "-still" : "")"
                if let existing = placed[place.index], existing.key == key, existing.isArt {
                    Self.frame(existing.view, in: place.square)
                    continue
                }
                let art = engine.cachedArt(for: place.emote, pixelSide: place.side, motion: motion)
                if let existing = placed[place.index], existing.key == key, art == nil {
                    Self.frame(existing.view, in: place.square)
                    continue
                }
                placed[place.index]?.view.removeFromSuperview()
                let view = art.map(Self.still(of:)) ?? Self.bone()
                Self.frame(view, in: place.square)
                host.insertSubview(view, at: 0)
                placed[place.index] = StandIn(key: key, view: view, isArt: art != nil)
            }
        }
        for index in Array(placed.keys) where !live.contains(index) {
            placed.removeValue(forKey: index)?.view.removeFromSuperview()
        }
    }

    /// Lets every square go: the players hold them, or the text changed.
    func removeAll() {
        guard !placed.isEmpty else { return }
        placed.values.forEach { $0.view.removeFromSuperview() }
        placed.removeAll()
    }

    private static func still(of art: AnimatedIconArt) -> UIView {
        let view = AnimatedIconView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.setArt(art, phase: art.posterFrame(), paused: true)
        return view
    }

    /// The emote's skeleton, still: a label nobody sees sweeps nothing.
    private static func bone() -> UIView {
        let bone = SkeletonBoneView(rounding: .fixed(0))
        bone.isUserInteractionEnabled = false
        bone.accessibilityElementsHidden = true
        bone.stillsMotion = { true }
        return bone
    }

    private static func frame(_ view: UIView, in square: CGRect) {
        view.frame = square
        if view is SkeletonBoneView {
            view.layer.cornerRadius = min(square.width, square.height) * EmoteSkeleton.cornerFraction
        }
    }
}
