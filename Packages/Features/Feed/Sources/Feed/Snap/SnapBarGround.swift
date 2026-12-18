import CoreModels
import DesignSystem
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
/// clip, the current page for a collection), and the band over it is a flat
/// veil (`mirrorVeil`) so the bar's white glyphs read over a bright clip. No
/// picture yet, a picture fitted on black, or Reduce Transparency: solid
/// black, as before — in light mode too, as the media chrome is dark.
/// It starts at the strip's BOTTOM then: the strip draws on the picture,
/// whose card runs a hair under it (`SnapMediaArea.underStripOverlap`).
@MainActor
enum SnapBarGround {
    /// The darkness the eye reads under the bar, over a white picture: the
    /// one value the owner tunes.
    static let target: CGFloat = 0.70
    /// The band's stops, in points: every row this far apart.
    static let stopSpacing: CGFloat = 8
    /// The veil over the mirror: with the band's own darkening
    /// (`MediaBackdrop.darkening`, 0.2) the mirror reads ~40 % darker than the
    /// picture. To tune on the device against #2760's white-frame measure.
    static let mirrorVeil: CGFloat = 0.25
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
    /// under everything else the page draws.
    private static func install(in chrome: SnapChromeView) -> GroundView {
        let ground = GroundView(caption: chrome.captionLabel)
        ground.isUserInteractionEnabled = false
        ground.translatesAutoresizingMaskIntoConstraints = false
        chrome.insertSubview(ground, aboveSubview: chrome.scrimClip)
        NSLayoutConstraint.activate([
            ground.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            ground.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            ground.bottomAnchor.constraint(equalTo: chrome.bottomAnchor),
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
        /// The picture's mirror, under the gradient.
        let mirror = MirrorView()
        /// The gradient, ABOVE the mirror: a layer of its own, added after the
        /// mirror's, since a view's own layer draws under its subviews.
        private let gradient = CAGradientLayer()
        private let tokens = NotificationTokens()

        init(caption: UIView) {
            self.caption = caption
            super.init(frame: .zero)
            accessibilityIdentifier = "feed.snap.bar-ground"
            clipsToBounds = true
            addSubview(mirror)
            layer.addSublayer(gradient)
            mirror.picture.onPresenceChange = { [weak self] in self?.setNeedsLayout() }
            tokens.observe(UIAccessibility.reduceTransparencyStatusDidChangeNotification) { [weak self] in
                self?.setNeedsLayout()
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        /// The alpha at each of its stops, top to bottom, as last laid out.
        private(set) var stopAlphas: [CGFloat] = []
        /// The picture stops at the strip (#2748): from the strip's bottom
        /// edge instead of its top, the mirror under a flat veil, or opaque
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

        /// Whether the picture's mirror shows under the band: the picture
        /// stops at the strip, the card has given it a picture, and the viewer
        /// has not asked for less transparency.
        var showsMirror: Bool {
            solid && mirror.picture.image != nil && !SnapBarGround.reducesTransparency()
        }

        /// The band's own alpha `y` points below its top.
        func bandAlpha(atBandY y: CGFloat) -> CGFloat {
            guard solid else { return SnapBarGround.bandAlpha(overScrim: scrimAlpha(atBandY: y)) }
            return showsMirror ? SnapBarGround.mirrorVeil : 1
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            mirror.isHidden = !showsMirror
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

        /// The height of the picture area above the band.
        var pictureAreaHeight: CGFloat = 0 {
            didSet { if pictureAreaHeight != oldValue { setNeedsLayout() } }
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
            picture.center = CGPoint(x: bounds.midX, y: pictureAreaHeight / 2)
        }

        /// The mirror's image view, telling the band when it gains or loses
        /// a picture: the veil and the black depend on it, and the frames
        /// that follow each other between those changes cost nothing more.
        final class Picture: UIImageView {
            var onPresenceChange: (() -> Void)?

            override var image: UIImage? {
                didSet { if (oldValue == nil) != (image == nil) { onPresenceChange?() } }
            }
        }
    }
}
