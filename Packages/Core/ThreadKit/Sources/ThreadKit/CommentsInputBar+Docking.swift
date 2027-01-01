import DesignSystem
import UIKit

/// THE FIELD STANDS IN FOR THE BAR'S (#3170, the owner 2026-12-25: « il
/// faudrait que ça soit le même input »). Docked, the composer's own field
/// wears the resting field's capsule and words, alone: no bubble round it, no
/// emote button in it. The quick composer lays it over that field and lets the keys carry
/// it (`QuickComposer`); it is the one capsule on screen from the first frame
/// to the last.
///
/// - **The capsule**: docked, as tall as the resting one, one line whatever
///   the draft.
/// - **The words** change IN the capsule, on one centre line, in one short
///   cross (`wordsCross`): never an empty capsule, never two to read.
/// - **What surrounds the field** comes and goes on its own (`shown`): its
///   glass materialises, as every glass, since an effect view takes no
///   partial alpha.
@MainActor
final class FieldDocking {
    /// ⚠️ The keyboard's notifications come inside UIKit's own animation: what
    /// is started there takes ITS duration and curve unless told not to, and
    /// the words crossed for the whole ride.
    static let ownPace: UIView.AnimationOptions = [
        .beginFromCurrentState, .allowUserInteraction, .overrideInheritedDuration, .overrideInheritedCurve,
        .overrideInheritedOptions,
    ]

    /// The resting field's words, in the composer's field.
    let words = UILabel()
    /// The capsule's height while docked; nil on the keys.
    fileprivate(set) var height: CGFloat?
    /// What stands round the field.
    struct Surroundings: OptionSet {
        let rawValue: Int
        /// The leading bubble, the bin in it while a take is kept.
        static let leading = Surroundings(rawValue: 1)
        /// The own bubble, which grows into the mic.
        static let ownBubble = Surroundings(rawValue: 2)
        static let all: Surroundings = [.leading, .ownBubble]
    }

    fileprivate(set) var shown: Surroundings = .all
    /// Whether both bubbles show round the field, and the emote button in it.
    var surrounds: Bool { shown == .all }
    /// Whether the field wears the resting one's capsule and words.
    var isDocked: Bool { height != nil && hasOwnWords }
    /// How much further in the resting words start than the composer's.
    fileprivate var wordsShift: CGFloat = 0
    /// The scale the resting words are drawn at (`LentFieldWords.scale`).
    fileprivate var wordsScale: CGFloat = 1
    fileprivate var hasOwnWords = false
}

extension CommentsInputBar {
    /// Puts the resting field's words in the field, hidden until docked.
    func takeRestingWords(_ resting: LentFieldWords?) {
        let label = docking.words
        docking.hasOwnWords = resting != nil
        label.text = resting?.text
        label.font = resting?.font
        label.textColor = resting?.ink
        let own = Self.placeholderInset(padding: textView.textContainer.lineFragmentPadding)
        docking.wordsShift = resting.map { $0.leading - own } ?? 0
        docking.wordsScale = resting?.scale ?? 1
        guard resting != nil, label.superview == nil else { return }
        label.isAccessibilityElement = false
        label.alpha = 0
        label.constrain(in: field.contentView) { _ in
            label.leadingAnchor.constraint(equalTo: placeholderLabel.leadingAnchor)
            label.centerYAnchor.constraint(equalTo: placeholderLabel.centerYAnchor)
        }
    }

    /// The field in the resting capsule's shape, `height` tall, or its own
    /// (nil). In the caller's animation, which lays out.
    func dockField(height: CGFloat?) {
        docking.height = height
        field.cornerConfiguration = .capsule(maximumRadius: height.map { max(Metrics.controlSize, $0) / 2 } ?? fieldCornerRadius)
        let side: CGFloat = effectiveUserInterfaceLayoutDirection == .rightToLeft ? -1 : 1
        let shift = height == nil ? 0 : docking.wordsShift * side
        placeholderLabel.transform = CGAffineTransform(translationX: shift, y: 0)
        // Scaled about their leading edge, which is where they are held.
        let words = docking.words, scale = docking.wordsScale
        let inwards = words.intrinsicContentSize.width * (1 - scale) / 2 * side
        words.transform = CGAffineTransform(translationX: shift - inwards, y: 0).scaledBy(x: scale, y: scale)
        updateFieldHeight()
        setNeedsLayout()
    }

    /// The resting words in the field, or the composer's own. The same words
    /// on both sides never blink.
    func showRestingWords(_ resting: Bool, animated: Bool) {
        let label = docking.words
        let same = label.text == placeholderLabel.text && !textView.hasText
        guard docking.hasOwnWords else { return }
        // All the composer's field holds: the draft, a take's strip. The emote
        // button comes and goes with the bubbles (`showSurroundings`).
        let own = field.contentView.subviews.filter { $0 !== label && $0 !== emoteButton && $0 !== leadingContent && $0 !== block.end }
        let leaving = resting ? own : [label], coming = resting ? [label] : own
        guard animated, !same else {
            for view in leaving { view.alpha = 0 }
            for view in coming { view.alpha = 1 }
            return
        }
        UIView.animate(
            withDuration: Self.wordsCross, delay: 0, options: FieldDocking.ownPace.union(.curveEaseInOut)
        ) {
            for view in leaving { view.alpha = 0 }
            for view in coming { view.alpha = 1 }
        }
    }

    /// One cross, the two shares adding up to one: the capsule never reads
    /// empty. Two frames at 60 Hz, steep in the middle: at most one is an even
    /// mix. At 0.05 s, linear, two frames read as two placeholders.
    static let wordsCross: TimeInterval = 1.0 / 30

    /// The bubbles round the field and the emote button in it, or gone. In
    /// the caller's animation.
    func showSurroundings(_ shown: FieldDocking.Surroundings) {
        docking.shown = shown
        let small = MotionPreference.reducesMotion ? CGAffineTransform.identity : .init(scaleX: 0.8, y: 0.8)
        // Centred on the bar's capsule, a little taller than they are.
        let lift = docking.height.map { min(0, (Metrics.controlSize - $0) / 2) } ?? 0
        let parts: [(glass: UIVisualEffectView, shows: Bool)] = [
            (leadingBubble, shown.contains(.leading)), (ownBubbleGlass, shown.contains(.ownBubble)),
        ]
        for (glass, shows) in parts {
            glass.contentView.alpha = shows ? 1 : 0
            glass.transform = shows ? .init(translationX: 0, y: lift) : small
            if !shows { glass.effect = nil }
        }
        bubbleBar.place(shown.contains(.ownBubble) ? .init(translationX: 0, y: lift) : small)
        if writesInBlock {
            for (view, shows) in [(leadingContent, shown.contains(.leading)), (block.end, shown.contains(.ownBubble))] {
                view.alpha = shows ? 1 : 0
                view.transform = shows ? .init(translationX: 0, y: lift) : small
            }
        }
        updateTrailingBubble()
        // Docked, a kept take has both bubbles and still no emote under it.
        emoteButton.alpha = shown == .all && !(docking.isDocked && keepsTake) ? 1 : 0
        applyFieldGlass()
    }

    /// The field's own words — the text, or the placeholder — and its emote
    /// button give way to a take's strip and come back after it, fading.
    func setFieldWordsShown(_ shown: Bool, animated: Bool) {
        guard !docking.isDocked else { return showDockedWords(shown, animated: animated) }
        let parts: [UIView] = [textView, placeholderLabel, emoteButton]
        let place = {
            self.textView.isHidden = !shown
            self.emoteButton.isHidden = !shown
            self.placeholderLabel.isHidden = !shown || self.hasDraft
        }
        guard animated, textView.isHidden == shown else {
            place()
            for part in parts { part.alpha = 1 }
            return
        }
        if shown {
            place()
            for part in parts { part.alpha = 0 }
            guard !writesInBlock else {
                bringBack(parts)
                return
            }
            UIView.animate(withDuration: MotionPace.duration(of: .element, .arriving, today: 0.25), delay: 0.08, options: [.beginFromCurrentState, .allowUserInteraction]) {
                for part in parts { part.alpha = 1 }
            }
        } else {
            UIView.animate(withDuration: writesInBlock ? Self.toolsGo : 0.15, delay: 0, options: [.beginFromCurrentState]) {
                for part in parts { part.alpha = 0 }
            } completion: { _ in
                guard self.voiceOverlay != nil else { return }
                place()
                for part in parts { part.alpha = 1 }
            }
        }
    }

    /// A take shows in the docked field, or has left it: the resting words
    /// give way at once and come back once it is gone, never two to read;
    /// the composer's own are not drawn there.
    func showDockedWords(_ shown: Bool, animated: Bool) {
        let label = docking.words
        guard animated else { return label.alpha = shown ? 1 : 0 }
        UIView.animate(
            withDuration: shown ? 0.14 : 0.06, delay: shown ? 0.07 : 0,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) { label.alpha = shown ? 1 : 0 }
    }
}
