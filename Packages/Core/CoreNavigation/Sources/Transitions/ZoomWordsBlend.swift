import UIKit

/// What the source's card is at rest, as far as a page of words is concerned
/// (#3229): what stands under the words as they leave, or before they come.
public enum ZoomRestingFace: Equatable, Sendable {
    /// A picture that fills the card — a media marker, a person's face in the
    /// row. It is whole behind the page the whole way: only the words fade.
    case picture
    /// A mark on a ground — a text marker's disc, its emote, a heard post's
    /// tile. It keeps its own size in the middle of the window, and is drawn
    /// only once the words are gone: two runs of words, or words over a mark,
    /// are never drawn together.
    case mark
}

/// THE FADES OF A PAGE OF WORDS IN A HERO (#3229), as arithmetic.
///
/// ⚠️ FROM THE WINDOW'S DRAWN SIZE, NEVER FROM A CLOCK. The present, the
/// tap-back, a grab, its cancel, a flight caught mid-air and scrubbed all move
/// one window; what it holds is a function of how large that window is drawn
/// (`ZoomPageWindowCard`), so every driver fades the same way and none of them
/// has a curve of its own to disagree with.
///
/// `share` is 0 at the page and 1 at the source.
///
///     share      0 ------------- 0.6 ---- 0.85 | 0.87 ---- 1
///     words      whole            leave    gone
///     mark                                       comes in
///     picture    whole, behind the words, all the way
public enum ZoomWordsBlend {
    /// How far a window drawn at `size` is from the page to the source: on
    /// the axis that travels most, so a wide source (a heard post's tile)
    /// reads as a square one does.
    public static func share(of size: CGSize, source: CGSize, page: CGSize) -> CGFloat {
        let across = page.width - source.width, down = page.height - source.height
        guard max(across, down) > 0 else { return 1 }
        let share = down >= across ? (page.height - size.height) / down : (page.width - size.width) / across
        return min(max(share, 0), 1)
    }

    /// The words: the live page, its ground with them.
    public static func words(at share: CGFloat, over face: ZoomRestingFace) -> CGFloat {
        switch face {
        // The held card never goes under 0.6 of the page (`minimumGrabScale`),
        // about 0.42 here: words under the finger stay whole.
        case .picture: 1 - ramp(share, from: 0.5, to: 0.82)
        case .mark: 1 - ramp(share, from: 0.62, to: 0.85)
        }
    }

    /// The source's own content.
    public static func face(at share: CGFloat, _ face: ZoomRestingFace) -> CGFloat {
        switch face {
        case .picture: 1
        case .mark: ramp(share, from: 0.87, to: 0.98)
        }
    }

    /// `opacity` over a present, page end last, as one animation for the render
    /// server: its keys are the flight's progress, and its timing the flight's
    /// own curve (`HeroTiming`), so it says at every moment what the window's
    /// size says.
    @MainActor
    static func opening(_ opacity: (CGFloat) -> CGFloat) -> CAKeyframeAnimation {
        let steps = 40
        let (first, second) = HeroTiming.curve
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = (0...steps).map { opacity(1 - CGFloat($0) / CGFloat(steps)) }
        fade.duration = HeroTiming.duration
        fade.timingFunction = CAMediaTimingFunction(
            controlPoints: Float(first.x), Float(first.y), Float(second.x), Float(second.y)
        )
        return fade
    }

    private static func ramp(_ value: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        min(max((value - start) / (end - start), 0), 1)
    }
}
