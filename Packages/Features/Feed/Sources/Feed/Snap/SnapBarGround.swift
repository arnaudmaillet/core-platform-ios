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
///   💬 Add a comment…          the scrim and the band composed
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
@MainActor
enum SnapBarGround {
    /// The darkness the eye reads under the bar, over a white picture: the
    /// one value the owner tunes.
    static let target: CGFloat = 0.70
    /// The band's stops, in points: every row this far apart.
    static let stopSpacing: CGFloat = 8

    /// The band's own alpha where the scrim is `scrim` dark, so the two read
    /// as `target` together. Never below zero where the scrim is darker.
    static func bandAlpha(overScrim scrim: CGFloat) -> CGFloat {
        guard scrim < 1 else { return 0 }
        return max(0, 1 - (1 - target) / (1 - scrim))
    }

    /// Shows the band on `chrome` (a live cell's or the flight's replica), or
    /// hides it. Made the first time it shows; its stops recomputed on every
    /// page (`applyColumnLayout`), whose caption places the scrim.
    static func apply(to chrome: SnapChromeView, shows: Bool) {
        let existing = chrome.subviews.lazy.compactMap { $0 as? GroundView }.first
        guard shows || existing != nil else { return }
        let ground = existing ?? install(in: chrome)
        ground.isHidden = !shows
        ground.setNeedsLayout()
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
            ground.topAnchor.constraint(equalTo: chrome.mediaPageBar.topAnchor),
        ])
        return ground
    }

    /// The band: a gradient whose stops compensate the scrim under them,
    /// recomputed whenever it moves within the scrim or changes size.
    final class GroundView: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        /// The page's caption: the scrim starts `SnapPageScrim.scrimLead`
        /// above its top (`SnapChromeView`'s scrim constraint).
        private weak var caption: UIView?

        init(caption: UIView) {
            self.caption = caption
            super.init(frame: .zero)
            accessibilityIdentifier = "feed.snap.bar-ground"
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        /// The alpha at each of its stops, top to bottom, as last laid out.
        private(set) var stopAlphas: [CGFloat] = []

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

        /// The band's own alpha `y` points below its top.
        func bandAlpha(atBandY y: CGFloat) -> CGFloat {
            SnapBarGround.bandAlpha(overScrim: scrimAlpha(atBandY: y))
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let gradient = layer as? CAGradientLayer, bounds.height > 0 else { return }
            let height = bounds.height
            var points = Array(stride(from: CGFloat(0), to: height, by: SnapBarGround.stopSpacing))
            points.append(height)
            stopAlphas = points.map { bandAlpha(atBandY: $0) }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gradient.colors = stopAlphas.map { UIColor.black.withAlphaComponent($0).cgColor }
            gradient.locations = points.map { NSNumber(value: Double($0 / height)) }
            CATransaction.commit()
        }
    }
}
