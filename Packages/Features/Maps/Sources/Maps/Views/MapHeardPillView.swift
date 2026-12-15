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
        let age: String?
        let reason: MapHeardReason
    }

    var onOpenProfile: (() -> Void)?
    var onOpenPost: (() -> Void)?
    /// The heard face's menu (#2928), set with each post the pill names.
    var menu: UIMenu? {
        get { surface.menu }
        set { surface.menu = newValue }
    }
    private(set) var content: Content?

    static let height: CGFloat = 32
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
    func show(_ content: Content, pipeline: ImagePipeline?) {
        guard content != self.content else { return }
        self.content = content
        surface.configuration?.attributedTitle = Self.title(content)
        setAvatar(content, pipeline: pipeline)
        // Two doors, as two buttons for VoiceOver: the face's own element
        // says who, when and why (#2925).
        accessibilityElements = [profileElement(content.name), postElement(content)]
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

    /// Leaves where it stands; no menu from it on its way. Hidden once gone.
    func leave(reduceMotion: Bool, completion: @escaping () -> Void) {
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
        element.accessibilityLabel = String(Self.detail(age: content.age, reason: content.reason).dropFirst(2))
        element.accessibilityHint = "Opens the post"
        element.accessibilityTraits = .button
        element.accessibilityFrameInContainerSpace = bounds
        return element
    }

    /// The pill's glass button: its menu opens on a long press, or once
    /// when asked (`openMenu`), then a tap is the pill's again.
    ///
    /// ⚠️ ITS MENU ALWAYS OPENS DOWNWARD (#2948, the owner 2026-12-15: opened
    /// upward, it hid the whole heard post). UIKit picks a button menu's side
    /// by the button's HALF OF THE SCREEN, not by the room: measured on the
    /// iOS 27 simulator (iPhone 17 Pro Max, 956 pt), the default
    /// `menuAttachmentPoint(for:)` is (0, +22.5) — down — while the button's
    /// centre is above the window's middle, and (0, −22.5) — up, the items
    /// reversed — past it (centre at 459 pt: down; at 497 pt: up). The
    /// attachment point is public and the menu still morphs out of the
    /// button: attached at the pill's bottom edge, it opened downward at
    /// every height measured, its top on the pill's. Where the room below is
    /// short, UIKit slides the whole menu up to the safe area's bottom — so
    /// the map rises first for a pill that low (`MapHeardMenuLift`).
    final class MenuSurface: UIButton {
        /// Asked as a long press starts the menu: true when the screen takes
        /// it over (the map rises first, then `openMenu`), so none opens now.
        var defersMenu: (() -> Bool)?

        override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
            CGPoint(x: super.menuAttachmentPoint(for: configuration).x, y: bounds.maxY)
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
