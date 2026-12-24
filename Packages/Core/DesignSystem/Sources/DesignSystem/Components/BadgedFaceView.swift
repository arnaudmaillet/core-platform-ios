import UIKit

/// A round face with a round badge on its edge, bottom right: the face is
/// really cut round the badge (`FaceBadgeCut`: a gap, rounded tips, no drawn
/// ring), so whatever is behind shows through the gap.
///
/// The share sheet's selected person (#2719) and the media page's author to
/// follow (#3151) wear it; each hands its own numbers (`Geometry`), its face
/// and its badge. The view takes the face's size: the badge stands partly
/// outside it, and is not clipped.
///
/// Where it is drawn, its badge comes with it: a flight's copy of the line is
/// configured like the page's, not told about the badge apart.
public final class BadgedFaceView: UIView {
    /// The numbers of one badge on one face.
    public struct Geometry: Equatable, Sendable {
        public let diameter: CGFloat
        public let badgeSide: CGFloat
        /// What the cut leaves round the badge.
        public let gap: CGFloat
        /// The rounding of the two tips where the cut meets the face's circle.
        public let tipRadius: CGFloat

        public init(diameter: CGFloat, badgeSide: CGFloat, gap: CGFloat, tipRadius: CGFloat) {
            self.diameter = diameter
            self.badgeSide = badgeSide
            self.gap = gap
            self.tipRadius = tipRadius
        }

        /// The badge's centre in the face: on its circle, on the
        /// bottom right diagonal.
        public var badgeCenter: CGPoint {
            let radius = diameter / 2
            let offset = radius * cos(.pi / 4)
            return CGPoint(x: radius + offset, y: radius + offset)
        }

        /// The badge's box in the face.
        public var badgeFrame: CGRect {
            CGRect(x: badgeCenter.x - badgeSide / 2, y: badgeCenter.y - badgeSide / 2, width: badgeSide, height: badgeSide)
        }

        /// The face's outline with the badge's cut open to `progress`.
        func cut(progress: CGFloat) -> CGPath {
            FaceBadgeCut.path(
                diameter: diameter, center: badgeCenter, cutRadius: badgeSide / 2 + gap, tipRadius: tipRadius,
                progress: progress
            )
        }
    }

    public let face: UIView
    public let badge: UIView
    public let geometry: Geometry
    /// Whether the badge is on the face, or on its way there.
    public private(set) var showsBadge = false

    private static let springStiffness: CGFloat = 320
    /// The face's mask while a cut is open or moving. A whole face carries
    /// none: a mask costs an offscreen pass.
    private let cut = CAShapeLayer()
    /// The current change, so an interrupted one's end does nothing.
    private var change = 0

    public init(face: UIView, badge: UIView, geometry: Geometry) {
        self.face = face
        self.badge = badge
        self.geometry = geometry
        super.init(frame: CGRect(x: 0, y: 0, width: geometry.diameter, height: geometry.diameter))
        addSubview(face)
        addSubview(badge)
        cut.frame = bounds
        cut.path = geometry.cut(progress: 0)
        badge.isHidden = true
        badge.alpha = 0
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: geometry.diameter),
            heightAnchor.constraint(equalToConstant: geometry.diameter)
        ])
        // From birth: a flight's copy may be drawn before a layout pass.
        placeParts()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        placeParts()
    }

    /// ⚠️ The badge by its centre and bounds, never its frame: it scales
    /// while it comes and goes.
    private func placeParts() {
        face.frame = CGRect(x: 0, y: 0, width: geometry.diameter, height: geometry.diameter)
        badge.bounds.size = CGSize(width: geometry.badgeSide, height: geometry.badgeSide)
        badge.center = geometry.badgeCenter
    }

    /// The badge comes or goes, and the face's cut opens or closes with it:
    /// one spring for both, from wherever an interrupted one had got to. At
    /// once under Reduce Motion and out of a window.
    public func setBadgeShown(_ shown: Bool, animated: Bool) {
        guard shown != showsBadge else { return }
        showsBadge = shown
        change += 1
        let from = cut.presentation()?.path ?? cut.path
        let target = geometry.cut(progress: shown ? 1 : 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cut.path = target
        CATransaction.commit()
        guard animated, window != nil, !MotionPreference.reducesMotion else {
            cut.removeAllAnimations()
            badge.layer.removeAllAnimations()
            badge.transform = .identity
            badge.alpha = shown ? 1 : 0
            settle()
            return
        }
        face.layer.mask = cut
        badge.isHidden = false
        let ownChange = change
        let morph = CASpringAnimation(keyPath: "path")
        morph.fromValue = from
        morph.toValue = target
        morph.stiffness = Self.springStiffness
        morph.damping = 2 * sqrt(Self.springStiffness)
        morph.duration = morph.settlingDuration
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, change == ownChange else { return }
            settle()
        }
        cut.add(morph, forKey: "cut")
        CATransaction.commit()
        UIView.animate(springDuration: morph.settlingDuration * 0.6, bounce: 0) {
            badge.transform = shown ? .identity : CGAffineTransform(scaleX: 0.01, y: 0.01)
            badge.alpha = shown ? 1 : 0
        }
    }

    /// At rest: the cut stays while the badge is there, and goes with it.
    private func settle() {
        face.layer.mask = showsBadge ? cut : nil
        badge.isHidden = !showsBadge
    }
}
