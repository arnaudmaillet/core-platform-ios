import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// Why the heard post plays (#2925), in two or three words: a friend's,
/// someone followed's, a new one, or the most popular nearby — the heard face
/// is the largest of the top three, which the likes pick.
enum MapHeardReason: Equatable {
    case friend
    case following
    case new
    case topNearby

    /// The reason for a post by someone the viewer knows so (`relation`) or
    /// a stranger (nil), published at `publishedAt` and seen or not. Pure.
    static func of(
        relation: MapKnownPeople.Relation?, publishedAt: Date?, isSeen: Bool, now: Date
    ) -> MapHeardReason {
        switch relation {
        case .friend: return .friend
        case .following: return .following
        case nil: return isNew(publishedAt: publishedAt, isSeen: isSeen, now: now) ? .new : .topNearby
        }
    }

    /// Whether a post published at `publishedAt` is new: unseen, from the
    /// last day.
    static func isNew(publishedAt: Date?, isSeen: Bool, now: Date) -> Bool {
        guard !isSeen, let publishedAt else { return false }
        return now.timeIntervalSince(publishedAt) < newWindow
    }

    /// A post stays new this long.
    static let newWindow: TimeInterval = 24 * 3600

    var title: String {
        switch self {
        case .friend: "Friend"
        case .following: "Following"
        case .new: "New"
        case .topNearby: "Top nearby"
        }
    }
}

/// The heard post's pill (#2925): one glass line under the
/// heard face — `avatar · first name · age · reason` ("Léa · 2h · New"),
/// four items at most, read at a glance. A tap on the name opens the
/// profile, anywhere else the post. The pill IS the face's menu's source
/// (#2928, the owner 2026-12-15): a system glass button whose own image and
/// title carry the avatar and the words, so the menu morphs out of the whole
/// pill and back into it — the faces are drawn in Metal and have no view of
/// their own to grow from. A long press on the pill opens it, as a long press
/// on the heard face does.
final class MapHeardPillView: UIView {
    /// What it says.
    struct Content: Equatable {
        let name: String
        let avatarURL: URL?
        /// The post's `age` ("2h"), shown.
        let age: String?
        let reason: MapHeardReason
        /// The same age as VoiceOver says it ("2 hours ago", #3028); the
        /// shown age when nil.
        var spokenAge: String?
    }

    var onOpenProfile: (() -> Void)?
    var onOpenPost: (() -> Void)?
    /// The heard face's menu (#2928), set with each post the pill names.
    var menu: UIMenu? {
        get { surface.menu }
        set { surface.menu = newValue }
    }
    private(set) var content: Content?

    /// Nonisolated: the step's comfort zone counts it (`MapSnappedNavTuning.crownPillRoom`).
    nonisolated static let height: CGFloat = 32
    static let avatarSide: CGFloat = 20
    /// The glass's insets round its avatar and words, and the gap between.
    static let leading: CGFloat = 6
    static let trailing: CGFloat = 12
    static let gap: CGFloat = 6

    /// The pill's glass: a system glass button, the menu's source — its
    /// content is the button's own, so it rides the menu's morph.
    let surface = MenuSurface(type: .custom)
    private static let nameFont = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold, maximumPointSize: 20)
    private static let detailFont = UIFont.scaledFont(forTextStyle: .subheadline, weight: .regular, maximumPointSize: 20)
    private var avatarTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        surface.configuration = Self.configuration(glass: true)
        addSubview(surface)
        surface.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: trailingAnchor),
            surface.topAnchor.constraint(equalTo: topAnchor),
            surface.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        // On the button itself: a control keeps its ancestors' taps.
        surface.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        isAccessibilityElement = false
        surface.isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `content`, the avatar from `pipeline`.
    ///
    /// ⚠️ THE NEW WORDS ARE DRAWN AT ONCE, UNANIMATED (#2948, the owner's
    /// recording 2026-12-15: an arriving pill showed the last person's words
    /// for ~150 ms, then cross-faded to the new ones). A pill that has left
    /// is hidden, and Core Animation draws no hidden layer: its label took
    /// the new words but its picture stayed the old person's. The arrival
    /// swaps the configuration for the glass one inside its animation, and
    /// the button animates its content's `contents` from that stale picture
    /// to the new one — the old words, fading in, under the new face. Laid
    /// out and drawn here, outside any animation, the label's picture holds
    /// the new words before anything animates
    /// (`aPillThatLeftTakesItsNewWordsBeforeItArrives`).
    func show(_ content: Content, pipeline: ImagePipeline?) {
        guard content != self.content else { return }
        self.content = content
        surface.configuration?.attributedTitle = Self.title(content)
        setAvatar(content, pipeline: pipeline)
        settleContent()
        // Two doors, as two buttons for VoiceOver: the face's own element
        // says who, when and why (#2925).
        accessibilityElements = [profileElement(content.name), postElement(content)]
    }

    /// Applies the button's configuration and draws it now, outside any
    /// animation — hidden or not.
    private func settleContent() {
        UIView.performWithoutAnimation {
            surface.setNeedsUpdateConfiguration()
            surface.layoutIfNeeded()
            Self.drawNow(surface.layer)
        }
    }

    private static func drawNow(_ layer: CALayer) {
        layer.displayIfNeeded()
        layer.sublayers?.forEach { drawNow($0) }
    }

    /// "Léa" in the label's weight, "· 2h · New" in the secondary one.
    private static func title(_ content: Content) -> AttributedString {
        var name = AttributedString(content.name)
        name.font = nameFont
        name.foregroundColor = .label
        var detail = AttributedString(" " + detail(age: content.age, reason: content.reason))
        detail.font = detailFont
        detail.foregroundColor = .secondaryLabel
        return name + detail
    }

    /// The avatar as the button's image: the initial at once, the picture
    /// once it arrives, cut round.
    private func setAvatar(_ content: Content, pipeline: ImagePipeline?) {
        avatarTask?.cancel()
        let initial = String(content.name.prefix(1)).uppercased()
        guard let url = content.avatarURL, let pipeline else {
            surface.configuration?.image = Self.monogram(initial)
            return
        }
        if let cached = pipeline.cachedImage(for: url, size: .avatar) {
            surface.configuration?.image = Self.round(cached)
            return
        }
        surface.configuration?.image = Self.monogram(initial)
        avatarTask = Task { [weak self] in
            guard let image = try? await pipeline.image(for: url, size: .avatar), !Task.isCancelled,
                  let self, self.content == content else { return }
            self.surface.configuration?.image = Self.round(image)
            self.settleContent()
        }
    }

    private static func round(_ image: UIImage) -> UIImage {
        let side = avatarSide
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).addClip()
            let scale = max(side / max(image.size.width, 1), side / max(image.size.height, 1))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2,
                                  width: size.width, height: size.height))
        }.withRenderingMode(.alwaysOriginal)
    }

    /// An author without a picture: their initial on the avatars' light grey
    /// ground (#2051).
    private static func monogram(_ initial: String) -> UIImage {
        let side = avatarSide
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let rect = CGRect(x: 0, y: 0, width: side, height: side)
            UIColor.systemGray4.setFill()
            UIBezierPath(ovalIn: rect).fill()
            let text = NSAttributedString(string: initial, attributes: [
                .font: UIFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: UIColor.white
            ])
            let size = text.size()
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2))
        }.withRenderingMode(.alwaysOriginal)
    }

    /// The line after the name: "· 2h · New".
    nonisolated static func detail(age: String?, reason: MapHeardReason) -> String {
        ([age].compactMap { $0 } + [reason.title]).map { "· " + $0 }.joined(separator: " ")
    }

    /// Its width for its content, at most `limit`.
    func fittingWidth(limit: CGFloat) -> CGFloat {
        let fitted = surface.systemLayoutSizeFitting(
            CGSize(width: UIView.layoutFittingCompressedSize.width, height: Self.height)
        ).width
        return min(limit, ceil(fitted))
    }

    // MARK: - Leaving and arriving (#2948)

    /// ⚠️ GLASS'S OWN DEMATERIALIZE, WITH A SCALE AND A FADE (#2948). UIKit
    /// materializes a glass effect set inside an animation and was shown
    /// dematerializing one set to nil (WWDC25, session 284). Measured on this
    /// pill — a `UIButton.Configuration.glass()`, which #2928's menu morph
    /// needs, so it is never rebuilt as a plain glass view —
    /// (`MapHeardPillViewMotionTests.measureTheGlasssOwnDematerialize`, iOS
    /// 27 simulator, 2026-12-15):
    /// - its background's `visualEffect` set to nil inside an animation: the
    ///   button holds no effect view and nothing glass animates — no way out;
    /// - a `UIVisualEffectView`'s `UIGlassEffect` set to nil: no animation at
    ///   all, as developers reported;
    /// - the CONFIGURATION swapped for a plain one with the same content
    ///   inside an animation: the glass's own filters animate out (refraction,
    ///   blur, highlights, its opacity) — the native dematerialize, and the
    ///   reverse materializes it.
    /// So the glass leaves and arrives the native way (`setGlass`), and the
    /// issue's scale and fade go with it, for the content the glass does not
    /// carry: leaving 1 → 0.85 and a fade in 0.2 s, arriving 0.85 → 1.04 → 1
    /// and a fade in 0.3 s. The fade is the pill's own alpha (an opacity
    /// animation on glass alone stayed hidden on iOS 26.1–26.2: here the glass
    /// goes by its own filters whatever the alpha shows); the scale is the
    /// button's, so a ride's scale on the pill (`MapsViewController.ridePill`)
    /// composes with it. Under Reduce Motion: the glass and the fade alone. At
    /// rest the pill is always glass: the menu morphs out of it (#2928).
    static let leftScale: CGFloat = 0.85
    static let arrivalOvershoot: CGFloat = 1.04
    static let leaveDuration: TimeInterval = 0.2
    static let arriveDuration: TimeInterval = 0.3

    /// Whether its glass is on: always at rest; off once it has left.
    private(set) var isMaterialized = true

    /// The button's configuration, its glass on or off, the content set apart.
    private static func configuration(glass: Bool) -> UIButton.Configuration {
        var configuration = glass ? UIButton.Configuration.glass() : UIButton.Configuration.plain()
        configuration.cornerStyle = .capsule
        configuration.imagePlacement = .leading
        configuration.imagePadding = gap
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: leading, bottom: 0, trailing: trailing)
        configuration.titleLineBreakMode = .byTruncatingTail
        return configuration
    }

    /// Its glass on or off with the same content: inside an animation, the
    /// glass materializes or dematerializes the system's way.
    private func setGlass(_ on: Bool) {
        guard isMaterialized != on, let current = surface.configuration else { return }
        var next = Self.configuration(glass: on)
        next.attributedTitle = current.attributedTitle
        next.image = current.image
        surface.configuration = next
        isMaterialized = on
    }

    // MARK: - Presence along a step (#2948, the owner's revision)

    /// The paused materialize a step scrubs, while one carries the pill.
    private var presenceAnimator: UIViewPropertyAnimator?

    /// Whether a step scrubs its presence now.
    var isScrubbingPresence: Bool { presenceAnimator != nil }

    /// ⚠️ A STEP SCRUBS THE GLASS'S OWN MATERIALIZE (#2948). The pill comes
    /// and goes with the faces' growth, frame by frame, so its glass cannot
    /// run on a clock: the materialize — the configuration swapped for the
    /// glass one, its fade and its scale — is one paused property animator,
    /// and `amount` is its `fractionComplete` (0 gone, 1 whole). A paused
    /// animator holds every Core Animation animation its block added, the
    /// glass's own filters included, at that fraction
    /// (`MapHeardPillViewMotionTests.measureTheScrubbedMaterialize`). No menu
    /// from it meanwhile. Under Reduce Motion: no scale, the glass and the
    /// fade alone — a cross-fade with the progress.
    func setPresence(_ amount: Double, reduceMotion: Bool) {
        isUserInteractionEnabled = false
        let animator = presenceAnimator ?? makePresenceAnimator(reduceMotion: reduceMotion)
        animator.fractionComplete = CGFloat(min(max(amount, 0), 1))
    }

    /// The scrubbed presence ends: whole, materialized and still (`whole`),
    /// or gone and hidden, its glass off.
    func settlePresence(whole: Bool) {
        guard let animator = presenceAnimator else { return }
        presenceAnimator = nil
        animator.stopAnimation(false)
        animator.finishAnimation(at: whole ? .end : .start)
        guard !whole else {
            alpha = 1
            surface.transform = .identity
            return
        }
        // A configuration is no animatable property: finished at its start,
        // the glass stays on unless set off again.
        UIView.performWithoutAnimation {
            setGlass(false)
            surface.layoutIfNeeded()
        }
        alpha = 0
        isHidden = true
    }

    /// From gone to whole, paused at its start: the glass off, no fade, the
    /// left scale — unanimated — then the materialize inside the animator.
    private func makePresenceAnimator(reduceMotion: Bool) -> UIViewPropertyAnimator {
        layer.removeAllAnimations()
        surface.layer.removeAllAnimations()
        let scale = Self.leftScale
        UIView.performWithoutAnimation {
            setGlass(false)
            surface.layoutIfNeeded()
        }
        alpha = 0
        surface.transform = reduceMotion ? .identity : CGAffineTransform(scaleX: scale, y: scale)
        isHidden = false
        let animator = UIViewPropertyAnimator(duration: Self.arriveDuration, curve: .linear) {
            self.setGlass(true)
            self.surface.layoutIfNeeded()
            self.alpha = 1
            self.surface.transform = .identity
        }
        animator.pausesOnCompletion = true
        animator.pauseAnimation()
        presenceAnimator = animator
        return animator
    }

    /// Leaves where it stands; no menu from it on its way. Hidden once gone.
    func leave(reduceMotion: Bool, completion: @escaping () -> Void) {
        settlePresence(whole: true)
        isUserInteractionEnabled = false
        guard !isHidden, alpha > 0.01 else {
            setGlass(false)
            isHidden = true
            alpha = 0
            return completion()
        }
        let scale = Self.leftScale
        UIView.animate(withDuration: Self.leaveDuration, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
            self.setGlass(false)
            self.alpha = 0
            if !reduceMotion { self.surface.transform = CGAffineTransform(scaleX: scale, y: scale) }
        } completion: { _ in
            if self.alpha < 0.01 { self.isHidden = true }
            completion()
        }
    }

    /// Arrives where it stands, its content already in it: its glass
    /// materializes with a light bounce in, or with a fade alone under
    /// Reduce Motion.
    func arrive(reduceMotion: Bool, completion: @escaping () -> Void) {
        settlePresence(whole: false)
        isHidden = false
        let from = Self.leftScale, over = Self.arrivalOvershoot
        if alpha < 0.01, !reduceMotion { surface.transform = CGAffineTransform(scaleX: from, y: from) }
        UIView.animate(withDuration: Self.arriveDuration, delay: 0, options: [.beginFromCurrentState]) {
            self.setGlass(true)
            if reduceMotion { self.alpha = 1 }
        } completion: { _ in
            guard reduceMotion else { return }
            self.isUserInteractionEnabled = true
            completion()
        }
        guard !reduceMotion else {
            surface.transform = .identity
            return
        }
        UIView.animateKeyframes(withDuration: Self.arriveDuration, delay: 0, options: [.beginFromCurrentState]) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.6) {
                self.alpha = 1
                self.surface.transform = CGAffineTransform(scaleX: over, y: over)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.6, relativeDuration: 0.4) {
                self.surface.transform = .identity
            }
        } completion: { _ in
            self.isUserInteractionEnabled = true
            completion()
        }
    }

    /// Opens the face's menu out of the pill (a long press on the heard
    /// face, #2928).
    func openMenu() {
        guard surface.menu != nil else { return }
        surface.showsMenuAsPrimaryAction = true
        surface.performPrimaryAction()
    }

    /// Where the avatar and the name end, from the pill's leading edge.
    private var nameEnd: CGFloat {
        guard let content else { return 0 }
        let name = (content.name as NSString).size(withAttributes: [.font: Self.nameFont]).width
        return Self.leading + Self.avatarSide + Self.gap + name + 4
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        if recognizer.location(in: self).x <= nameEnd { onOpenProfile?() } else { onOpenPost?() }
    }

    private func profileElement(_ name: String) -> UIAccessibilityElement {
        let element = PillElement(accessibilityContainer: self) { [weak self] in self?.onOpenProfile?() }
        element.accessibilityLabel = name
        element.accessibilityHint = "Opens their profile"
        element.accessibilityTraits = .button
        element.accessibilityFrameInContainerSpace = CGRect(x: 0, y: 0, width: nameEnd, height: Self.height)
        return element
    }

    private func postElement(_ content: Content) -> UIAccessibilityElement {
        let element = PillElement(accessibilityContainer: self) { [weak self] in self?.onOpenPost?() }
        element.accessibilityLabel = [content.spokenAge ?? content.age, content.reason.title].compactMap { $0 }.joined(separator: ", ")
        element.accessibilityHint = "Opens the post"
        element.accessibilityTraits = .button
        element.accessibilityFrameInContainerSpace = bounds
        return element
    }

    /// The pill's glass button: its menu opens on a long press, or once
    /// when asked (`openMenu`), then a tap is the pill's again.
    ///
    /// ⚠️ ITS MENU OPENS AWAY FROM THE FACE (#2948, the owner 2026-12-15:
    /// "under the annotation, downward; above it, upward" — opened toward the
    /// face it hid the whole heard post). UIKit picks a button menu's side by
    /// the button's HALF OF THE SCREEN, not by the room: measured on the iOS
    /// 27 simulator (iPhone 17 Pro Max, 956 pt), the default
    /// `menuAttachmentPoint(for:)` is (0, +22.5) — down — while the button's
    /// centre is above the window's middle, and (0, −22.5) — up, the items
    /// reversed — past it (centre at 459 pt: down; at 497 pt: up); attached
    /// at y = 0 or at the bottom edge it opened downward at every height
    /// measured, its top on the pill's. The attachment point is public and
    /// the menu still morphs out of the button: a pill under its face
    /// attaches it at its bottom edge (down), a pill above it at UIKit's own
    /// upward point (`opensUpward`). Where the room that way is short, UIKit
    /// slides the whole menu back over the pill and the face — so the map
    /// moves first for a pill short of room (`MapHeardMenuLift`).
    final class MenuSurface: UIButton {
        /// Asked as a long press starts the menu: true when the screen takes
        /// it over (the map moves first, then `openMenu`), so none opens now.
        var defersMenu: (() -> Bool)?
        /// The pill stands above its face: its menu opens upward.
        var opensUpward = false

        override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
            let system = super.menuAttachmentPoint(for: configuration)
            return CGPoint(x: system.x, y: Self.attachment(opensUpward: opensUpward, system: system.y, bounds: bounds))
        }

        /// Where its menu attaches, vertically: the bottom edge (down), or
        /// UIKit's own upward point — above the pill — when it opens up. Pure.
        nonisolated static func attachment(opensUpward: Bool, system: CGFloat, bounds: CGRect) -> CGFloat {
            guard opensUpward else { return bounds.maxY }
            return system != 0 ? -abs(system) : -bounds.height
        }

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
        ) -> UIContextMenuConfiguration? {
            if defersMenu?() == true { return nil }
            return super.contextMenuInteraction(interaction, configurationForMenuAtLocation: location)
        }

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
            showsMenuAsPrimaryAction = false
        }

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
            showsMenuAsPrimaryAction = false
        }
    }

    private final class PillElement: UIAccessibilityElement {
        private let action: @MainActor () -> Void
        init(accessibilityContainer: Any, action: @escaping @MainActor () -> Void) {
            self.action = action
            super.init(accessibilityContainer: accessibilityContainer)
        }

        override func accessibilityActivate() -> Bool {
            MainActor.assumeIsolated { action() }
            return true
        }
    }
}
