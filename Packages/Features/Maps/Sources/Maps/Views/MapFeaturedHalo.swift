import CoreModels
import DesignSystem
import MediaCore
import UIKit

/// The marker the map's featured post speaks for (the text bubble, #2203, the
/// owner, 2026-11-09; any post since #2610): over its neighbours, and
///
/// - **a text post:** a little larger, its bubble round it
///   (`MapTextBubbleView`). No ring and no wave: the bubble says which
///   marker it is (the owner, 2026-11-09);
/// - **a media post:** no bubble (the owner's device check, 2026-11-29: the
///   picture under a bubble was far too large) — the marker itself grows,
///   where it stands, into a rounded rect at its media's own shape
///   (`grownSize`: the area of a 168 pt square), and its clip plays in it
///   (`MapFeaturedPlayback`) or its whole picture shows.
///
/// One for a single marker and a group alike: each view holds one and
/// hands it its picture (`card`).
@MainActor
final class MapFeaturedHalo {
    /// Told when a bubble goes with its view, back to the pool: whatever it
    /// was showing — a clip playing in it — stops (#2610).
    var onRetire: (() -> Void)?

    /// How much larger the featured marker stands.
    static let scale: CGFloat = 1.22
    /// How much larger a featured MEDIA marker grows: 56 pt → 168 pt, the
    /// side of the square whose area every grown shape keeps. Its corner, its
    /// ring and its shadow stay the marker's (the owner, 2026-11-29: a larger
    /// corner made a portrait card a capsule).
    static let mediaScale: CGFloat = 3.0
    /// How a grown marker moves (the owner, 2026-11-29: organic and fluid,
    /// a slight size reduction before it grows, and the reverse).
    ///
    /// - **Marker → preview:** it squeezes to 0.9× (≈ 50 pt) in 0.12 s, eased,
    ///   then springs out to its size and shape (damping 0.65: about 6.5 % of
    ///   the travel, 4–5 pt past it), settling — about 0.57 s in all.
    /// - **Preview → marker:** the mirror: it swells to 1.05× in 0.1 s, then
    ///   springs down to the marker, landing near-critically (damping 0.8,
    ///   about a point under 56) — 0.5 s.
    /// - **The late shape morph:** the grow's spring alone.
    ///
    /// ⚠️ THE TURN IS AT REST, AND IT HAS TO BE. The anticipation ends on an
    /// ease-out (velocity 0) and the spring starts from velocity 0: the size
    /// reverses direction there, so its speed passes through zero whatever
    /// drives it, and both segments meeting at zero is what keeps the curve
    /// free of a kink (a spring started with the squeeze's speed would carry
    /// it further INWARD first).
    static let motion = Motion(
        squeeze: 0.9, squeezeDuration: 0.12, swell: 1.05, swellDuration: 0.1,
        grow: Spring(damping: 0.65, duration: 0.45), shrink: Spring(damping: 0.8, duration: 0.4)
    )

    /// A grown marker's motion: its anticipations and its springs.
    struct Motion: Equatable {
        /// The marker's size before it grows, ×, and how long it takes.
        let squeeze: CGFloat
        let squeezeDuration: TimeInterval
        /// The grown card's size before it shrinks, ×, and how long it takes.
        let swell: CGFloat
        let swellDuration: TimeInterval
        let grow: Spring
        let shrink: Spring
    }

    /// A spring: its damping ratio and the time it takes to settle.
    struct Spring: Equatable {
        let damping: CGFloat
        let duration: TimeInterval
    }

    /// One segment of a move: an eased anticipation, or a spring.
    enum Phase: Equatable {
        case anticipation(TimeInterval)
        case spring(Spring)
    }

    /// Runs `animations` as `phase`, calling `completion` once it ends — a
    /// spring once it SETTLES: UIKit solves a damped spring to settle in its
    /// duration, so the completion is the rest, not a nominal end. Injected
    /// by the tests, which end each phase by hand.
    typealias Animate = @MainActor (
        _ phase: Phase, _ animations: @escaping () -> Void, _ completion: @escaping (Bool) -> Void
    ) -> Void
    var animate: Animate = { phase, animations, completion in
        let options: UIView.AnimationOptions = [.allowUserInteraction, .beginFromCurrentState]
        switch phase {
        case .anticipation(let duration):
            UIView.animate(
                withDuration: duration, delay: 0, options: options.union(.curveEaseInOut),
                animations: animations, completion: completion
            )
        case .spring(let spring):
            UIView.animate(
                withDuration: spring.duration, delay: 0, usingSpringWithDamping: spring.damping,
                initialSpringVelocity: 0, options: options, animations: animations, completion: completion
            )
        }
    }

    /// Bumped by every move, so a superseded one's later phases never run.
    private var motionGeneration = 0
    /// Whether a move is under way: one that turns round starts from where
    /// the card is, with no anticipation.
    private(set) var isMoving = false
    /// Whether the move is in its anticipation: a shape learnt meanwhile is
    /// the spring's target, not a move of its own (it would cut the squeeze).
    private var isAnticipating = false

    /// The shapes a grown marker takes, as width ÷ height: from a portrait
    /// 9:16 to a landscape 16:9; a media past either is shown at the limit.
    static let aspectRange: ClosedRange<CGFloat> = (9.0 / 16)...(16.0 / 9)

    /// A grown marker's size for a media `aspect` (width ÷ height, nil:
    /// not known yet → square), from a marker `side` wide at rest: the area
    /// of a square `mediaScale` larger, at the aspect, clamped to
    /// `aspectRange`. 1:1 → 168 × 168, 16:9 → 224 × 126, 9:16 → 126 × 224. Pure.
    static func grownSize(aspect: CGFloat?, side: CGFloat) -> CGSize {
        let square = side * mediaScale
        let known = aspect.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
        let shape = min(max(known, aspectRange.lowerBound), aspectRange.upperBound)
        return CGSize(width: (square * shape.squareRoot()).rounded(), height: (square / shape.squareRoot()).rounded())
    }

    /// Whether the marker grew (a media post): its card is the featured
    /// post's picture.
    private(set) var isGrown = false
    /// The grown card, for its hit area.
    private weak var grownCard: PinCardView?
    /// The media's shape the grown marker takes (width ÷ height); nil until
    /// it is known — square meanwhile.
    private(set) var grownAspect: CGFloat?
    /// The post a grown marker speaks for — set by its host when it features
    /// it (a media post has no bubble to say so).
    var grownPostID: PostID?

    private(set) var isFeatured = false {
        didSet { if isFeatured != oldValue { onFootprintChange?() } }
    }
    private var bubble: MapTextBubbleView?
    /// What the bubble says: the same again (the map moving) changes nothing.
    private var bubbleContent: MapTextBubbleView.Content?

    /// Features `card`, in `host`, or takes it back — its bubble with it.
    /// `grows`: a media marker, which grows instead (`grow`).
    func set(_ featured: Bool, card: UIView, in host: UIView, animated: Bool, grows: Bool = false) {
        guard featured != isFeatured else { return }
        isFeatured = featured
        if grows || isGrown, let card = card as? PinCardView {
            return grow(featured, card: card, in: host, animated: animated)
        }
        // A marker no longer featured says nothing.
        if !featured { setBubble(nil, card: card, in: host, animated: animated) }
        let grown = featured ? CGAffineTransform(scaleX: Self.scale, y: Self.scale) : .identity
        guard animated, host.window != nil, !MotionPreference.reducesMotion else {
            card.transform = grown
            return
        }
        UIView.animate(springDuration: 0.45, bounce: featured ? 0.35 : 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
            card.transform = grown
        }
    }

    /// Back to rest at once — a view going back to the pool.
    func reset(card: UIView) {
        if bubble != nil || isGrown { onRetire?() }
        onRetire = nil
        if isGrown, let card = card as? PinCardView {
            card.layer.removeAllAnimations()
            card.bounds = CGRect(origin: .zero, size: CGSize(width: baseSide, height: baseSide))
            card.isReshaping = false
            Self.restoreLive(on: card)
            isGrown = false
            grownPostID = nil
            grownAspect = nil
        }
        bubble?.layer.removeAllAnimations()
        bubble?.removeFromSuperview()
        bubble = nil
        bubbleContent = nil
        guard isFeatured else { return }
        isFeatured = false
        card.transform = .identity
    }

    // MARK: - The grown marker (a media post)

    /// The card's side at rest, before it grew.
    private var baseSide: CGFloat = 0

    // MARK: - The packed faces' pose (#2629)

    /// Set while the marker stands over a packed face (Mapbox's Metal faces):
    /// at rest the card is that face — a circle `side` wide, no tile — and a
    /// media post grows from it to what a 56 pt marker grows to, on the
    /// marker's corner, and folds back to the circle. Nil: the marker's own
    /// tile, as on MapKit.
    struct FacePose: Equatable {
        /// The face's diameter: the card's side at rest.
        var side: CGFloat
    }

    /// The face the card stands for; a fold lands on its `side` as it is
    /// when the fold starts (`MapFacesHandoverSteps.prepareFold`).
    var facePose: FacePose?

    /// Told when the room the featured view takes changes (`footprint`): the
    /// faces make room for it (#2629).
    var onFootprintChange: (() -> Void)?

    /// How much larger than its rest the featured view stands at the peak of
    /// its moves: the grow spring's overshoot (about 6.5 %), the fold's 1.05×
    /// swell, the bubble's bounce. The faces make room for that much, or a
    /// neighbour at the room's edge is covered for those frames (filmed).
    static let motionPeak: CGFloat = 1.08

    /// The room the featured view takes at rest, centred on its place: the
    /// grown card's size, the bubble's, or the marker standing larger; nil
    /// when it is not featured.
    var footprint: CGSize? {
        guard isFeatured else { return nil }
        if isGrown { return Self.grownSize(aspect: grownAspect, side: grownFromSide) }
        if let bubble { return bubble.bounds.size }
        let side = (facePose?.side ?? baseSideAtRest) * Self.scale
        return CGSize(width: side, height: side)
    }

    /// The side a grown marker's area comes from: a 56 pt media marker's
    /// over a face, else the card's own at rest.
    private var grownFromSide: CGFloat { facePose == nil ? baseSide : PinCardView.Face.media.side }

    /// The card's side at rest when it has not grown: the bubble's marker.
    private var baseSideAtRest: CGFloat { grownCard?.bounds.width ?? PinCardView.Face.text.side }

    /// The card at rest over a face: grown, on the marker's tile (its mask);
    /// back at the face, a circle — no tile. Nothing without a face.
    private static func restingCorner(on card: PinCardView, pose: FacePose?, grown: Bool) {
        guard let pose else { return }
        card.restingCornerOverride = grown ? nil : pose.side / 2
    }

    /// The corner a move ends on, over a face: the marker's grown, the
    /// circle at rest. Nil: the card's own corner, untouched.
    private func faceCorner(grows: Bool, size: CGSize) -> CGFloat? {
        guard facePose != nil else { return nil }
        return grows ? PinCardView.cornerRadius : min(size.width, size.height) / 2
    }

    /// A media marker grows — or shrinks back — about its centre, which is
    /// its place on the map: its BOUNDS animate, from the 56 pt tile to a
    /// rounded rect at the media's shape (`grownSize`) with the tile's own
    /// corners, its ring and its shadow the marker's (`PinCardView`'s mask at
    /// any size, `AvatarShape.path(in:cornerSide:)`).
    ///
    /// - **No transform, ever.** The card is its real size at every frame,
    ///   so it is sharp at rest and there is no swap: a transformed card
    ///   traded for its real size once lost its ring, the tile's mask
    ///   rounding with the size while the ring kept its 56 pt corner. And a
    ///   non-uniform scale would stretch the corner and the ring.
    /// - **On its circular corner while it moves** (`isReshaping`): a mask
    ///   does not animate; the circular corner matches the tile within a
    ///   third of a point, so the mask's return at rest does not show.
    /// - **The picture uncrops**: aspect-fill in the square marker, the whole
    ///   frame at the media's shape.
    /// - ⚠️ THE CLIP'S SURFACE SITS OUT THE MOTION: a sample-buffer layer
    ///   does not re-render its video rect during an animated bounds change,
    ///   so it fades back in once the card has its size; the still under it
    ///   shows meanwhile.
    private func grow(_ grows: Bool, card: PinCardView, in host: UIView, animated: Bool) {
        if grows {
            guard !isGrown else { return }
            isGrown = true
            grownCard = card
            baseSide = facePose?.side ?? card.bounds.width
        } else {
            guard isGrown else { return }
            isGrown = false
            grownPostID = nil
            grownAspect = nil
            // Over a face, the fold lands on the face as it stands now.
            if let facePose { baseSide = facePose.side }
        }
        onFootprintChange?()
        reshape(card, in: host, animated: animated, anticipates: true)
    }

    /// The grown marker takes its media's shape (width ÷ height) — known
    /// late, it morphs to it.
    func setGrownAspect(_ aspect: CGFloat?, in host: UIView, animated: Bool) {
        guard isGrown, let card = grownCard, aspect != grownAspect else { return }
        let before = Self.grownSize(aspect: grownAspect, side: grownFromSide)
        grownAspect = aspect
        guard Self.grownSize(aspect: aspect, side: grownFromSide) != before else { return }
        onFootprintChange?()
        guard !isAnticipating else { return }
        reshape(card, in: host, animated: animated, anticipates: false)
    }

    /// The card at its size for the state: grown at its media's shape, or
    /// back at rest.
    /// Where a move ends: grown at the media's shape, or the marker.
    private func targetSize(grows: Bool) -> CGSize {
        grows ? Self.grownSize(aspect: grownAspect, side: grownFromSide) : CGSize(width: baseSide, height: baseSide)
    }

    private func reshape(_ card: PinCardView, in host: UIView, animated: Bool, anticipates: Bool) {
        let grows = isGrown
        let size = targetSize(grows: grows)
        isAnticipating = false
        let moves = animated && host.window != nil && !MotionPreference.reducesMotion
        let live = card.videoRenderView
        motionGeneration += 1
        let generation = motionGeneration
        guard moves else {
            isMoving = false
            UIView.performWithoutAnimation {
                card.layer.removeAllAnimations()
                card.bounds = CGRect(origin: .zero, size: size)
                card.isReshaping = false
                if let corner = faceCorner(grows: grows, size: size) { card.setCornerRadius(corner) }
                Self.restingCorner(on: card, pose: facePose, grown: grows)
                card.layoutIfNeeded()
                Self.restoreLive(on: card)
            }
            return
        }
        // A move that turns round goes from where the card IS: no
        // anticipation, the spring picking up from the current size.
        let turnsRound = isMoving
        isMoving = true
        // The clip's surface renders through the whole move, whatever plays
        // in it: laid out once at the size it frames, only its transform
        // moving (`MapFeaturedHalo+Live`). Playback is not this motion's.
        let framed = grows ? size : live.bounds.size
        UIView.performWithoutAnimation {
            card.isReshaping = true
            Self.layOutLive(on: card, framing: framed)
        }
        let motion = Self.motion
        let toRest: () -> Void = { [weak self, weak card] in
            // The ring, the corner, the shadow and the uncrop are the card's
            // own layout: they ride its bounds, overshoot included — on its
            // circular corner meanwhile, no mask to clip the ring.
            guard let self, let card, self.motionGeneration == generation else { return }
            self.isAnticipating = false
            // Read now: a shape learnt during the anticipation is the target.
            let size = self.targetSize(grows: grows)
            if grows, size != live.bounds.size {
                UIView.performWithoutAnimation { Self.layOutLive(on: card, framing: size) }
            }
            let corner = self.faceCorner(grows: grows, size: size)
            self.animate(.spring(grows ? motion.grow : motion.shrink), {
                card.bounds = CGRect(origin: .zero, size: size)
                if let corner { card.setCornerRadius(corner) }
                card.layoutIfNeeded()
                Self.poseLive(on: card, at: size)
            }, { [weak self, weak card] _ in
                // The spring has settled: the card is at rest — back on its
                // tile, its clip's surface back to filling it. Nothing here
                // starts, stops or reveals the clip. A move that superseded
                // this one owns the rest.
                guard let self, let card, self.motionGeneration == generation else { return }
                self.isMoving = false
                UIView.performWithoutAnimation {
                    card.isReshaping = false
                    Self.restingCorner(on: card, pose: self.facePose, grown: grows)
                    Self.restoreLive(on: card)
                }
            })
        }
        #if DEBUG
        MapFeaturedMotionLog.follow(card)
        #endif
        guard anticipates, !turnsRound else { return toRest() }
        // The anticipation: the marker gathers itself before it grows, the
        // card swells a breath before it shrinks — about its centre.
        let now = card.bounds.size
        let factor = grows ? motion.squeeze : motion.swell
        let gathered = CGSize(width: (now.width * factor).rounded(), height: (now.height * factor).rounded())
        isAnticipating = true
        // A face squeezes as a circle; a grown card swells on its corner.
        let gatheredCorner = facePose != nil && grows ? min(gathered.width, gathered.height) / 2 : nil
        animate(.anticipation(grows ? motion.squeezeDuration : motion.swellDuration), {
            card.bounds = CGRect(origin: .zero, size: gathered)
            if let gatheredCorner { card.setCornerRadius(gatheredCorner) }
            card.layoutIfNeeded()
            Self.poseLive(on: card, at: gathered)
        }, { _ in toRest() })
    }

    // MARK: - The bubble

    /// The bubble round the featured marker with `content`, or none.
    ///
    /// It starts as the marker's own circle, where it stands, and unfolds
    /// both ways; the marker slides to its top-left corner (#2330) and the
    /// author and the words appear on its right as it opens. Centred
    /// on the marker's place, always — it may run off the screen, as the map
    /// does — and it moves with the map, as the marker does. Its glass
    /// materialises as it opens and dissolves as it folds: the system's own
    /// glass animation.
    ///
    /// `imagePipeline` loads a showcase card's photo (#2216).
    func setBubble(
        _ content: MapTextBubbleView.Content?, card: UIView, in host: UIView, animated: Bool,
        imagePipeline: ImagePipeline? = nil
    ) {
        let moves = animated && host.window != nil && !MotionPreference.reducesMotion
        guard let content else {
            bubbleContent = nil
            guard let leaving = bubble else { return }
            bubble = nil
            onFootprintChange?()
            return fold(leaving, card: card, animated: moves)
        }
        if bubble != nil, content == bubbleContent { return }
        defer { onFootprintChange?() }
        bubbleContent = content
        let shown = bubble ?? MapTextBubbleView()
        let isNew = bubble == nil
        bubble = shown
        let grown = card.bounds.width * Self.scale
        UIView.performWithoutAnimation {
            shown.markerSide = grown
            shown.imagePipeline = imagePipeline
            shown.setContent(content)
            // Behind the marker, which rides in it.
            if shown.superview !== host || (host.subviews.firstIndex(of: shown) ?? 0) > (host.subviews.firstIndex(of: card) ?? 0) {
                host.insertSubview(shown, belowSubview: card)
            }
        }
        let size = shown.bounds.size
        let centre = card.center
        // Where the marker rides in the bubble: its top-left corner (#2330),
        // the bubble still centred on the marker's place.
        let inBubble = shown.markerCentre
        let marker = CGPoint(x: centre.x - size.width / 2 + inBubble.x, y: centre.y - size.height / 2 + inBubble.y)
        let resting = CGAffineTransform(translationX: marker.x - card.center.x, y: marker.y - card.center.y)
            .scaledBy(x: Self.scale, y: Self.scale)
        guard isNew, moves else {
            UIView.performWithoutAnimation {
                shown.bounds = CGRect(origin: .zero, size: size)
                shown.center = centre
                shown.setWordsShown(true)
                shown.setGlass(true)
                shown.layoutIfNeeded()
            }
            card.transform = resting
            return
        }
        let folded = grown + 2 * MapTextBubbleView.markerPadding
        UIView.performWithoutAnimation {
            shown.bounds = CGRect(x: 0, y: 0, width: folded, height: folded)
            shown.center = card.center
            shown.setWordsShown(false)
            shown.setGlass(false)
            shown.layoutIfNeeded()
        }
        let options: UIView.AnimationOptions = [.allowUserInteraction, .beginFromCurrentState]
        // The glass materialises as the bubble opens out of the marker.
        UIView.animate(springDuration: 0.6, bounce: 0.15, options: options) {
            shown.setGlass(true)
            shown.bounds = CGRect(origin: .zero, size: size)
            shown.center = centre
            shown.layoutIfNeeded()
            card.transform = resting
        }
        UIView.animate(withDuration: 0.3, delay: 0.18, options: options) { shown.setWordsShown(true) }
    }

    /// The reverse: the words go, the marker slides home and the bubble
    /// folds back into its circle, its glass dissolving; then it is gone.
    private func fold(_ leaving: MapTextBubbleView, card: UIView, animated: Bool) {
        let home = isFeatured ? CGAffineTransform(scaleX: Self.scale, y: Self.scale) : .identity
        guard animated else {
            leaving.removeFromSuperview()
            card.transform = home
            return
        }
        let folded = leaving.markerSide + 2 * MapTextBubbleView.markerPadding
        UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState]) { leaving.setWordsShown(false) }
        UIView.animate(springDuration: 0.5, bounce: 0, options: [.beginFromCurrentState]) {
            leaving.bounds = CGRect(x: 0, y: 0, width: folded, height: folded)
            leaving.center = card.center
            leaving.layoutIfNeeded()
            leaving.setGlass(false)
            card.transform = home
        } completion: { _ in
            leaving.removeFromSuperview()
        }
    }

    /// The bubble's frame in its marker's view, while it shows: the whole
    /// bubble takes the marker's tap (the owner, 2026-11-09).
    var bubbleHitFrame: CGRect? {
        if isGrown, let grownCard { return grownCard.frame }
        guard let bubble, !bubble.isHidden else { return nil }
        return bubble.frame
    }

    /// The post the bubble speaks for, while one shows.
    var bubblePostID: PostID? { isGrown ? grownPostID : bubble == nil ? nil : bubbleContent?.postID }

    /// The bubble, while one shows — a media post's picture in it.
    var bubbleView: MapTextBubbleView? { bubble }
}

/// A marker the map can feature: a lone pin or a group (#2203, #2610).
@MainActor
protocol MapFeaturingMarker: MapMotionMarker {
    var featuredHalo: MapFeaturedHalo { get }
    func setFeatured(_ featured: Bool, animated: Bool)
    func setBubble(_ content: MapTextBubbleView.Content?, animated: Bool)
}

extension MapFeaturingMarker {
    /// The post the bubble speaks for, while one shows.
    var bubblePostID: PostID? { featuredHalo.bubblePostID }
    /// The featured media post's grown marker (#2610): what the hero leaves
    /// from and what its clip plays in.
    var featuredMediaCard: PinCardView? { featuredHalo.isGrown ? card : nil }
}
