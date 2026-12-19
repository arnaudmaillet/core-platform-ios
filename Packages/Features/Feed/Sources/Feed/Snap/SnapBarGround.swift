import CoreModels
import DesignSystem
import LaunchArguments
import PostGrid
import UIKit

/// The dark band under the page strip (#2651, the owner's fourth and
/// fifth device checks): the page's footer (`SnapPageFooter`) — the field's
/// own capsule, the raw emotes and their counts — stands on no glass, so
/// the page under it is one even darkness.
///
/// ```
///   caption …                  the calibrated scrim alone (#2175)
///   ───── page strip ─────     the band starts HERE, sharply (#2252)
///   ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓       one darkness, `target`, down to the edge:
///   ↗ ☆ 💬 ♥ │ 😆 🔥 …        the scrim and the band composed
/// ```
///
/// ⚠️ THE SCRIM UNDER IT IS A RAMP, the band a flat look: a flat alpha over
/// the ramp would read darker at the bottom than at the strip. So each row's
/// alpha is what makes the two compose to `target`:
/// `1 − (1 − scrim)(1 − band) = target`, with the scrim's own curve
/// (`SnapPageScrim.scrimAlpha`), read where the scrim stands on this page
/// (its top follows the caption). Above the strip nothing changes.
/// The default layout's media pages only — the flight's replica included;
/// the classic screen and text pages never show it.
///
/// A BLURRED MIRROR OF THE PICTURE when the picture stops at the strip
/// (#3012, the owner after Instagram; it reverses #2748's solid black): under
/// the strip and down to the screen's bottom, the picture area's bottom band
/// flipped, so the row under the line reflects the picture's last row and the
/// colours meet with no seam. The picture is the card's blurred band
/// (`LiveMediaBackdrop.mirror`: a still for a photo, live for the watched
/// clip, the current page for a collection), and the band over it is a veil
/// that carries the scrim on down (below) so the bar's white glyphs read
/// over a bright clip. No picture yet, a picture fitted on black, or Reduce
/// Transparency: solid black, as before — in light mode too, as the media
/// chrome is dark.
/// It starts at the strip's BOTTOM then: the strip draws on the picture,
/// whose card runs a hair under it (`SnapMediaArea.underStripOverlap`).
///
/// ⚠️ THE BLUR COMES IN ABOVE THE LINE, PROGRESSIVELY (#3012, the owner's
/// device check: "progressive over a fairly short height above the progress
/// line, exactly as Instagram does"). Measured on their Reels recording, the
/// picture is sharp until ~20 pt above the line, softens over the next ~14 pt
/// and is wholly blurred from ~6 pt above it; the mirror carries on under the
/// line with no step in sharpness or darkness. So the same blurred picture,
/// upright, fades in over the picture's last `rampHeight` points
/// (`RampView`, under the scrim like the picture).
///
/// ⚠️ ONE GRADIENT THROUGH THE LINE (#3012, the owner's next device check:
/// ours "s'arrête / s'accumule au niveau de la progress bar", Instagram's
/// does not). Over a white clip, Instagram's darkening runs on through its
/// line to the screen's bottom, smooth and never lighter (0.82 of white at
/// the line, 0.61 at the bottom). Ours stopped at the line, and the veil
/// over the mirror eased back to 0.25: over white, the bar read 153 of 255
/// from 25 pt under the line where the picture's last row read 60 (the
/// simulator, a page with its comment band). So the veil
/// starts at the scrim's darkness at the line and keeps darkening as
/// Instagram's does (`mirrorFalloff`), never lighter than `mirrorVeil`.
@MainActor
enum SnapBarGround {
    /// The darkness the eye reads under the bar, over a white picture: the
    /// one value the owner tunes.
    static let target: CGFloat = 0.70
    /// The band's stops, in points: every row this far apart.
    static let stopSpacing: CGFloat = 8
    /// The least the veil over the mirror ever is, `veilLead` under the line:
    /// with the band's own darkening (`MediaBackdrop.darkening`, 0.2) the
    /// mirror reads at least ~40 % darker than the picture, as the owner saw
    /// it under the glyphs. The scrim is darker than this at the line on
    /// every page laid out so far, so the floor holds only if it is not.
    static let mirrorVeil: CGFloat = 0.25
    /// How far under the line the floor takes to come in, eased: from the
    /// scrim's darkness, never lighter.
    static let veilLead: CGFloat = 24
    /// The share of the light left at the line that the veil takes away per
    /// point under it: Instagram's composite over a white clip, fitted from
    /// its line to the screen's bottom (0.82 → 0.61 of white over 88 pt,
    /// a straight line: 0.28 % of the line's light per point). The
    /// reflection's first row is as dark as the picture's last, and the bar
    /// darkens on down to the screen's edge, never lighter.
    static let mirrorFalloff: CGFloat = 0.0028
    /// How far above the strip's line the picture starts to blur.
    static let rampHeight: CGFloat = 20
    /// The blurred picture's opacity over the sharp one, by points above the
    /// strip's line, top to bottom — fitted to the sharpness measured on the
    /// owner's Instagram recording (288 frames): a blend that leaves 30 % of
    /// the detail when whole gives 0.92 at 18 pt, 0.76 at 15, 0.49 at 11,
    /// 0.35 at 6 and 0.30 at the line. Under the line: wholly blurred.
    static let rampStops: [(above: CGFloat, opacity: CGFloat)] = [
        (rampHeight, 0), (15, 0.35), (11, 0.75), (6, 0.93), (3, 1), (0, 1),
    ]
    /// Whether the mirror gives way to solid black. Injectable for tests.
    static var reducesTransparency: () -> Bool = { UIAccessibility.isReduceTransparencyEnabled }

    /// The band's own alpha where the scrim is `scrim` dark, so the two read
    /// as `target` together. Never below zero where the scrim is darker.
    static func bandAlpha(overScrim scrim: CGFloat) -> CGFloat {
        guard scrim < 1 else { return 0 }
        return max(0, 1 - (1 - target) / (1 - scrim))
    }

    /// Shows the band on `chrome` (a live cell's or the flight's replica), or
    /// hides it. Made the first time it shows; its stops recomputed on every
    /// page (`applyColumnLayout`), whose caption places the scrim. `solid`:
    /// the picture stops at the strip (#2748), the band is its mirror under a
    /// veil, or opaque black (#3012).
    static func apply(to chrome: SnapChromeView, shows: Bool, solid: Bool = false) {
        let existing = chrome.subviews.lazy.compactMap { $0 as? GroundView }.first
        guard shows || existing != nil else { return }
        let ground = existing ?? install(in: chrome)
        ground.isHidden = !shows
        ground.solid = solid
        ground.setNeedsLayout()
    }

    /// The mirror's picture on `chrome`, installed (hidden) if the band is not
    /// there yet: what the page's card feeds (`SnapMediaCardView.setBarMirror`)
    /// and a flight's replica is given its still on.
    static func mirrorPicture(in chrome: SnapChromeView) -> UIImageView {
        let ground = chrome.subviews.lazy.compactMap { $0 as? GroundView }.first ?? {
            let ground = install(in: chrome)
            ground.isHidden = true
            return ground
        }()
        return ground.mirror.picture
    }

    /// From the strip's top edge to the page's bottom, above the scrim and
    /// under everything else the page draws; its blur ramp above the strip,
    /// UNDER the scrim, as the picture it blurs: the scrim's darkness over the
    /// picture's last rows stays as it is.
    private static func install(in chrome: SnapChromeView) -> GroundView {
        let ground = GroundView(caption: chrome.captionLabel, scrim: chrome.scrimView)
        ground.isUserInteractionEnabled = false
        ground.translatesAutoresizingMaskIntoConstraints = false
        chrome.insertSubview(ground, aboveSubview: chrome.scrimClip)
        #if DEBUG
        if SnapInstagramScrim.isOn { ground.installInstagramScrim(in: chrome) }
        #endif
        let ramp = ground.ramp
        ramp.translatesAutoresizingMaskIntoConstraints = false
        chrome.insertSubview(ramp, belowSubview: chrome.scrimClip)
        NSLayoutConstraint.activate([
            ground.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            ground.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            ground.bottomAnchor.constraint(equalTo: chrome.bottomAnchor),
            ramp.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            ramp.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            ramp.bottomAnchor.constraint(equalTo: chrome.mediaPageBar.bottomAnchor),
            ramp.heightAnchor.constraint(equalToConstant: RampView.height),
        ])
        ground.stripTop = ground.topAnchor.constraint(equalTo: chrome.mediaPageBar.topAnchor)
        ground.stripBottom = ground.topAnchor.constraint(equalTo: chrome.mediaPageBar.bottomAnchor)
        ground.stripTop?.isActive = true
        return ground
    }

    /// The band: a gradient whose stops compensate the scrim under them,
    /// recomputed whenever it moves within the scrim or changes size — over
    /// the mirror when the picture stops at the strip.
    final class GroundView: UIView {
        /// The page's caption: the scrim starts `SnapPageScrim.scrimLead`
        /// above its top (`SnapChromeView`'s scrim constraint).
        private weak var caption: UIView?
        /// The scrim itself, whose darkness at the line the mirror starts from.
        private weak var scrim: UIView?
        /// The scrim moving (a comment surface shown or gone): the mirror's
        /// first rows follow its darkness.
        private var scrimObservation: NSKeyValueObservation?
        /// The picture's mirror, under the gradient.
        let mirror = MirrorView()
        /// The picture's blur coming in above the strip: a sibling under the
        /// scrim (`install`), shown with the mirror, faded with the band.
        let ramp = RampView()
        /// The gradient, ABOVE the mirror: a layer of its own, added after the
        /// mirror's, since a view's own layer draws under its subviews.
        private let gradient = CAGradientLayer()
        private let tokens = NotificationTokens()

        init(caption: UIView, scrim: UIView) {
            self.caption = caption
            self.scrim = scrim
            super.init(frame: .zero)
            // ⚠️ `@Sendable` and a hop when off the main thread (see
            // `VideoRenderView`'s readiness observation for the trap).
            scrimObservation = scrim.layer.observe(\.position) { @Sendable [weak self] _, _ in
                guard Thread.isMainThread else {
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.setNeedsLayout() } }
                    return
                }
                MainActor.assumeIsolated { self?.setNeedsLayout() }
            }
            accessibilityIdentifier = "feed.snap.bar-ground"
            clipsToBounds = true
            addSubview(mirror)
            layer.addSublayer(gradient)
            mirror.picture.onPresenceChange = { [weak self] in self?.setNeedsLayout() }
            mirror.picture.upright = ramp.picture
            mirror.ramp = ramp
            #if DEBUG
            if LaunchArgument.scrimWhitePage.isPassed() { paintsWhiteClip() }
            #endif
            tokens.observe(UIAccessibility.reduceTransparencyStatusDidChangeNotification) { [weak self] in
                self?.setNeedsLayout()
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        #if DEBUG
        /// `-scrim-instagram`'s overlay, standing in for the scrim.
        fileprivate(set) var instagramScrim: SnapInstagramScrimView?
        #endif

        /// The ramp is the band's: hidden and faded with it (the side list's
        /// reveal fades the band, `SnapFooterReveal`).
        override var isHidden: Bool {
            didSet {
                ramp.isHidden = isHidden || !showsMirror
                #if DEBUG
                syncInstagramScrim()
                #endif
            }
        }

        override var alpha: CGFloat {
            didSet { ramp.alpha = alpha }
        }

        /// The alpha at each of its stops, top to bottom, as last laid out.
        private(set) var stopAlphas: [CGFloat] = []
        /// The picture stops at the strip (#2748): from the strip's bottom
        /// edge instead of its top, the mirror under its veil, or opaque
        /// black at every stop with no mirror to show (#3012).
        var solid = false {
            didSet {
                guard solid != oldValue else { return }
                stripTop?.isActive = !solid
                stripBottom?.isActive = solid
                setNeedsLayout()
            }
        }
        /// Its top on the strip's top (the default) or bottom (`solid`).
        fileprivate(set) var stripTop: NSLayoutConstraint?
        fileprivate(set) var stripBottom: NSLayoutConstraint?

        /// The scrim's darkness `y` points below this band's top: its own
        /// curve, at this row's depth below the scrim's top.
        ///
        /// ⚠️ READ OFF THE CAPTION, A SIBLING LAID OUT IN THE SAME PASS — NOT
        /// OFF THE SCRIM'S VIEW, nested in its clip: read before the scrim's
        /// frame had landed, every row took the ramp's far end (darker than
        /// `target`) and the band drew nothing (filmed over a white page on
        /// the iPhone 18 Pro and 17 Pro Max simulators).
        func scrimAlpha(atBandY y: CGFloat) -> CGFloat {
            guard let caption, caption.superview === superview else { return 0 }
            let scrimTop = caption.frame.minY - SnapPageScrim.scrimLead
            return SnapPageScrim.scrimAlpha(at: frame.minY + y - scrimTop)
        }

        /// The scrim's darkness at the band's top, read off the SCRIM: its top
        /// follows the comment band or the subtitles when they show
        /// (`SnapChromeCommentSurfaces`), not only the caption — 0.3 by the
        /// caption where the line stood under 0.7 on a page with comments
        /// (measured on the simulator). Its clip is laid out first, the trap
        /// `scrimAlpha(atBandY:)` names.
        func scrimAlphaAtLine() -> CGFloat {
            guard let scrim, !scrim.isHidden, let clip = scrim.superview, clip.superview === superview else {
                return scrimAlpha(atBandY: 0)
            }
            clip.layoutIfNeeded()
            let top = clip.convert(scrim.frame, to: superview).minY
            return SnapPageScrim.scrimAlpha(at: frame.minY - top)
        }

        /// Whether the picture's mirror shows under the band: the picture
        /// stops at the strip, the card has given it a picture, and the viewer
        /// has not asked for less transparency.
        var showsMirror: Bool {
            solid && mirror.hasPicture && !SnapBarGround.reducesTransparency()
        }

        /// The band's own alpha `y` points below its top.
        func bandAlpha(atBandY y: CGFloat) -> CGFloat {
            guard solid else { return SnapBarGround.bandAlpha(overScrim: scrimAlpha(atBandY: y)) }
            guard showsMirror else { return 1 }
            #if DEBUG
            if instagramScrim != nil { return SnapInstagramScrim.veilAlpha(under: y) }
            #endif
            // The light the scrim leaves at the line, falling on as Instagram's.
            let leftAtLine = 1 - scrimAlphaAtLine()
            let falloff = max(0, 1 - SnapBarGround.mirrorFalloff * y)
            let progress = min(1, max(0, y / SnapBarGround.veilLead))
            let eased = progress * progress * (3 - 2 * progress)
            return max(1 - leftAtLine * falloff, SnapBarGround.mirrorVeil * eased)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            mirror.isHidden = !showsMirror
            ramp.isHidden = isHidden || !showsMirror
            #if DEBUG
            syncInstagramScrim()
            #endif
            ramp.pictureAreaHeight = frame.minY
            // The picture area is everything above the band: the chrome is the
            // page, and the band's top is the strip's bottom.
            mirror.frame = bounds
            mirror.pictureAreaHeight = frame.minY
            guard bounds.height > 0 else { return }
            let height = bounds.height
            var points = Array(stride(from: CGFloat(0), to: height, by: SnapBarGround.stopSpacing))
            points.append(height)
            stopAlphas = points.map { bandAlpha(atBandY: $0) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.frame = bounds
            gradient.colors = stopAlphas.map { UIColor.black.withAlphaComponent($0).cgColor }
            gradient.locations = points.map { NSNumber(value: Double($0 / height)) }
            CATransaction.commit()
        }
    }
}

extension SnapBarGround {
    /// The picture area's bottom band, reflected under the strip: an image
    /// view the size of the picture area, flipped about the strip's line and
    /// clipped to the band. Its picture is already blurred and darkened (the
    /// card's band, `MediaBackdrop`), drawn aspect-fill as the card draws
    /// its picture and its band, so the reflection lines up with both.
    final class MirrorView: UIView {
        let picture = Picture()
        /// The ramp above the strip, which draws the same pages upright.
        weak var ramp: RampView?

        /// The height of the picture area above the band.
        var pictureAreaHeight: CGFloat = 0 {
            didSet { if pictureAreaHeight != oldValue { setNeedsLayout() } }
        }

        /// ⚠️ A COLLECTION'S MIRROR MOVES WITH ITS PAGES (#3012, the owner's
        /// device check: « le fond du blur se met à jour que lorsque le média
        /// est bien en place »). Each page's picture, blurred, stands in its
        /// own slot, side by side as the pages are, and the strip follows the
        /// carousel's scroll (`setScrollPosition`) on the same frame — so the
        /// reflection under the line slides with the picture over it. The
        /// page in front of the viewer is `picture` (live for a playing
        /// clip); the others are stills (`neighbours`).
        private(set) var slots = PageSlots()
        private(set) var neighbours: [Int: UIImageView] = [:]
        /// The blurred stills, by page, kept while their source picture is
        /// the same: a page's cover lands once, the strip is set often.
        private var blurred: [Int: (source: ObjectIdentifier, image: UIImage)] = [:]
        /// The pictures pages the viewer has left were showing, already
        /// blurred (`hold`): they win over the covers until the post changes.
        private var held: [Int: UIImage] = [:]
        /// The first page's cover, to tell a new post from the same one.
        private var firstCover: ObjectIdentifier?

        /// Page `page` keeps `picture` (the mirror's own, blurred) while it is
        /// beside the one in front of the viewer.
        func hold(_ picture: UIImage, onPage page: Int) {
            held[page] = picture
        }

        /// A collection's pages: their pictures (nil: none yet, or fitted on
        /// black), the one in front of the viewer, and the distance between
        /// two pages. No pages: a single picture, the mirror as before.
        func setPages(_ covers: [UIImage?], current: Int, stride: CGFloat) {
            let first = covers.first.flatMap { $0.map(ObjectIdentifier.init) }
            if covers.count != slots.count || first != firstCover {
                held.removeAll()
                firstCover = first
            }
            var stills: [Int: UIImage] = [:]
            for (page, cover) in covers.enumerated() where page != current {
                if let kept = held[page] { stills[page] = kept; continue }
                guard let cover else { blurred[page] = nil; continue }
                let id = ObjectIdentifier(cover)
                if let kept = blurred[page], kept.source == id { stills[page] = kept.image; continue }
                guard let image = MediaBackdrop.blurred(cover) else { continue }
                blurred[page] = (id, image)
                stills[page] = image
            }
            blurred = blurred.filter { $0.key < covers.count && $0.key != current }
            slots.count = covers.count
            slots.current = current
            slots.stride = stride
            let had = hasPicture
            Self.sync(&neighbours, to: stills, in: self, flipped: true)
            ramp?.setPages(stills, slots: slots)
            setNeedsLayout()
            // The band's veil and black depend on whether anything reflects.
            if hasPicture != had { superview?.setNeedsLayout() }
        }

        /// Whether anything reflects: the current page's picture, or a page
        /// beside it — a clip page whose first frame has not come yet leaves
        /// its own slot dark, never the whole bar black while the page next
        /// to it is still on screen.
        var hasPicture: Bool { picture.image != nil || !neighbours.isEmpty }

        /// Where the carousel is between its pages, as a fraction (its
        /// `onScrollPosition`): the strip moves to it at once.
        func setScrollPosition(_ position: CGFloat) {
            guard slots.position != position else { return }
            slots.position = position
            ramp?.setScrollPosition(position)
            // Laid out now, in the scroll's own turn: the strip and the pages
            // over it move in the same commit.
            setNeedsLayout()
            layoutIfNeeded()
        }

        /// Keeps one image view per page that has a still, under the current
        /// page's picture.
        static func sync(_ views: inout [Int: UIImageView], to stills: [Int: UIImage], in host: UIView,
                         flipped: Bool) {
            for (page, view) in views where stills[page] == nil {
                view.removeFromSuperview()
                views[page] = nil
            }
            for (page, image) in stills {
                let view = views[page] ?? {
                    let view = UIImageView()
                    view.contentMode = .scaleAspectFill
                    view.clipsToBounds = true
                    if flipped { view.transform = CGAffineTransform(scaleX: 1, y: -1) }
                    host.insertSubview(view, at: 0)
                    views[page] = view
                    return view
                }()
                view.image = image
            }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            clipsToBounds = true
            picture.contentMode = .scaleAspectFill
            picture.clipsToBounds = true
            // The upside-down picture: its top row at the bottom.
            picture.transform = CGAffineTransform(scaleX: 1, y: -1)
            addSubview(picture)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layoutSubviews() {
            super.layoutSubviews()
            // ⚠️ BOUNDS AND CENTRE, NEVER `frame`, under a transform. The
            // picture area [0, h] above the band, reflected about the band's
            // top, is [0, h] in the band's own coordinates.
            picture.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: pictureAreaHeight)
            picture.center = CGPoint(x: bounds.midX + slots.offset(of: slots.current), y: pictureAreaHeight / 2)
            for (page, view) in neighbours {
                view.bounds = picture.bounds
                view.center = CGPoint(x: bounds.midX + slots.offset(of: page), y: pictureAreaHeight / 2)
            }
        }

        /// The mirror's image view, telling the band when it gains or loses
        /// a picture: the veil and the black depend on it, and the frames
        /// that follow each other between those changes cost nothing more.
        ///
        /// ⚠️ AND IT HANDS EACH PICTURE TO THE RAMP (`upright`), with the
        /// cross-fade the band gave it if any: one band feeds this one view
        /// (`LiveMediaBackdrop.mirror`), and the blur above the strip must be
        /// the same frame as the reflection under it, or the line shows a seam.
        final class Picture: UIImageView {
            var onPresenceChange: (() -> Void)?
            /// The ramp's upright copy of the picture.
            weak var upright: UIImageView?

            override var image: UIImage? {
                didSet {
                    if let upright {
                        if let fade = layer.animation(forKey: LiveMediaBackdrop.transitionKey) {
                            upright.layer.add(fade, forKey: LiveMediaBackdrop.transitionKey)
                        }
                        upright.image = image
                    }
                    if (oldValue == nil) != (image == nil) { onPresenceChange?() }
                }
            }
        }
    }

    /// Where each page of a collection stands beside the one in front of the
    /// viewer, for the mirror and the ramp (#3012): page `i` is
    /// `(i − position) × stride` from the page's own place. One page (or none,
    /// a single picture): everything at zero, the mirror as it always was.
    struct PageSlots: Equatable {
        var count = 0
        var current = 0
        var stride: CGFloat = 0
        var position: CGFloat = 0

        func offset(of page: Int) -> CGFloat {
            guard count > 1 else { return 0 }
            return (CGFloat(page) - position) * stride
        }
    }

    /// The picture's blur coming in over its last `rampHeight` points above
    /// the strip (#3012): the mirror's picture, UPRIGHT this time, over the
    /// picture area as the card draws it, seen through a fade from nothing to
    /// whole (`rampStops`). Under the strip the mirror takes over from the very
    /// same frame, reflected: sharp → blurred → its reflection, no edge.
    ///
    /// A blend, not a blur whose radius grows (no public API draws one live):
    /// over ~14 pt the two read as the picture going soft, as Instagram's does.
    final class RampView: UIView {
        /// The ramp's height: `rampHeight` above the strip, and the strip.
        static let height = SnapBarGround.rampHeight + SnapMediaPageBarView.thickness
        /// The blurred picture, upright, the size of the picture area.
        let picture = UIImageView()
        private let fade = CAGradientLayer()
        /// A collection's other pages, upright, beside it (`MirrorView`).
        private(set) var neighbours: [Int: UIImageView] = [:]
        private var slots = PageSlots()

        /// The mirror's pages, upright: the blur above the line slides with
        /// the pages as the reflection under it does.
        func setPages(_ stills: [Int: UIImage], slots: PageSlots) {
            self.slots = slots
            MirrorView.sync(&neighbours, to: stills, in: self, flipped: false)
            setNeedsLayout()
        }

        func setScrollPosition(_ position: CGFloat) {
            guard slots.position != position else { return }
            slots.position = position
            setNeedsLayout()
            layoutIfNeeded()
        }

        /// The height of the picture area, from the page's top to the strip's
        /// bottom: where the ramp's picture lines up with the card's.
        var pictureAreaHeight: CGFloat = 0 {
            didSet { if pictureAreaHeight != oldValue { setNeedsLayout() } }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            accessibilityIdentifier = "feed.snap.bar-ground.ramp"
            isUserInteractionEnabled = false
            isHidden = true
            clipsToBounds = true
            picture.contentMode = .scaleAspectFill
            picture.clipsToBounds = true
            addSubview(picture)
            layer.mask = fade
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        /// The fade's opacity at each `rampStops` point, top to bottom, and
        /// where it stands in the ramp (0 its top, 1 the strip's bottom).
        static var fadeStops: [(location: CGFloat, opacity: CGFloat)] {
            SnapBarGround.rampStops.map { stop in
                ((SnapBarGround.rampHeight - stop.above) / height, stop.opacity)
            } + [(1, 1)]
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // The picture area [0, h] of the page, in the ramp's own space.
            picture.frame = CGRect(x: slots.offset(of: slots.current), y: -frame.minY,
                                   width: bounds.width, height: pictureAreaHeight)
            for (page, view) in neighbours {
                view.frame = picture.frame.offsetBy(dx: slots.offset(of: page) - slots.offset(of: slots.current), dy: 0)
            }
            let stops = Self.fadeStops
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fade.frame = bounds
            fade.colors = stops.map { UIColor.black.withAlphaComponent($0.opacity).cgColor }
            fade.locations = stops.map { NSNumber(value: Double($0.location)) }
            CATransaction.commit()
        }
    }
}

#if DEBUG
extension SnapBarGround.GroundView {
    /// `-scrim-instagram`: the overlay above the line, over the scrim's clip
    /// and under the band (`SnapInstagramScrim`).
    fileprivate func installInstagramScrim(in chrome: SnapChromeView) {
        let overlay = SnapInstagramScrimView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        chrome.insertSubview(overlay, belowSubview: self)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: chrome.mediaPageBar.bottomAnchor),
            overlay.heightAnchor.constraint(equalToConstant: SnapInstagramScrim.height),
        ])
        instagramScrim = overlay
    }

    /// Instagram's gradient stands in for ours while the band shows over a
    /// picture that stops at the strip; the scrim comes back otherwise.
    fileprivate func syncInstagramScrim() {
        guard let overlay = instagramScrim else { return }
        let replaces = solid && !isHidden
        overlay.isHidden = !replaces
        scrim?.superview?.isHidden = replaces
        overlay.update(ramp: !ramp.isHidden)
    }

    /// `-scrim-white-page` (#2175): the mirror and the ramp show a white
    /// clip's band — white under the band's darkening (`MediaBackdrop`, 0.2)
    /// — so the whole bottom gradient is measured over white, as
    /// Instagram's was (#3012).
    fileprivate func paintsWhiteClip() {
        for picture in [mirror.picture, ramp.picture] as [UIImageView] {
            let band = UIView(frame: picture.bounds)
            band.backgroundColor = UIColor(white: 0.8, alpha: 1)
            band.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            picture.addSubview(band)
        }
    }
}
#endif
