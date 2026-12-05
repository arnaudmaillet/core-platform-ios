import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The share sheet's quick-send row: a horizontally scrolling strip of people
/// the viewer can send this profile to, avatar over name, led by a Search
/// bubble.
///
/// A scroll view over a stack, not a collection view: the row is capped at a
/// dozen items that are all built at once, so a collection view's recycling
/// would be machinery with nothing to recycle.
final class ShareTargetsView: UIView {
    private enum Metrics {
        static let avatarDiameter: CGFloat = 56
        static let itemWidth: CGFloat = 72
        /// Fixed so the sheet's detent is stable: the row reserves its height
        /// before the targets land, and an async arrival fills it in rather
        /// than resizing the sheet under the user's thumb.
        static let height: CGFloat = 92
        /// How many placeholders the skeleton shows. Enough to fill the row on
        /// the widest phone, so the loading state doesn't read as "four
        /// results" and then grow.
        static let skeletonCount = 6
    }

    var onSelect: ((ShareTarget) -> Void)?
    /// A post's sheet (#2719): a tap selects, and a selected face wears a
    /// check. Off, a tap sends at once.
    var selects = false
    /// The leading Search bubble. Always present — including while loading, so
    /// the one action that works without data is reachable immediately.
    var onSearch: (() -> Void)?

    private let scrollView = UIScrollView()
    private let row = UIStackView()
    /// Each face's check and button, by target, so a selection flips them in
    /// place rather than rebuilding the row.
    private var checks: [ShareTarget: (badge: UIView, button: UIButton, cut: CAShapeLayer)] = [:]
    /// Who is selected, mirrored from the sheet: a render keeps their checks.
    private var selectedTargets: Set<ShareTarget> = []
    private let imagePipeline: ImagePipeline?

    /// - Parameter inset: the host's horizontal margin. Applied as a CONTENT
    ///   inset rather than a frame inset, which is the whole point of the row:
    ///   the scroll view itself reaches the sheet's edges, so the first and
    ///   last avatars scroll in from under the rounded corners instead of
    ///   being clipped against a margin.
    init(imagePipeline: ImagePipeline?, inset: CGFloat) {
        self.imagePipeline = imagePipeline
        super.init(frame: .zero)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.contentInset = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
        // Off, so an avatar isn't shaved at the row's bounds as it scrolls
        // past the edge.
        scrollView.clipsToBounds = false
        scrollView.pin(to: self)

        row.axis = .horizontal
        row.alignment = .top
        row.spacing = Spacing.md
        row.constrain(in: scrollView) { parent in
            row.topAnchor.constraint(equalTo: parent.topAnchor)
            row.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
            row.leadingAnchor.constraint(equalTo: parent.leadingAnchor)
            row.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
            row.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        }
        heightAnchor.constraint(equalToConstant: Metrics.height).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }


    // MARK: - States

    /// Placeholders, shown from the first frame while the social graph is read.
    ///
    /// The row is never empty and never changes height, so the sheet's detent
    /// is settled before the data lands — the alternative (hiding the row until
    /// it fills) made the sheet grow under the user a beat after it opened.
    /// - Parameter leadingSearch: false while the sheet is already in search,
    ///   where a Search bubble would be a button back to where you are.
    func renderSkeletons(leadingSearch: Bool = true) {
        reset()
        if leadingSearch { row.addArrangedSubview(makeSearchItem()) }
        for _ in 0..<Metrics.skeletonCount {
            row.addArrangedSubview(makeSkeletonItem())
        }
    }

    func render(_ targets: [ShareTarget], leadingSearch: Bool = true) {
        reset()
        if leadingSearch { row.addArrangedSubview(makeSearchItem()) }
        for target in targets {
            row.addArrangedSubview(makeItem(for: target))
        }
    }

    private func reset() {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        checks = [:]
    }

    /// Checks or clears `target`'s face (#2719), popping the check in.
    func setSelected(_ selected: Bool, for target: ShareTarget, animated: Bool) {
        if selected { selectedTargets.insert(target) } else { selectedTargets.remove(target) }
        guard let item = checks[target] else { return }
        item.button.accessibilityValue = selected ? "Selected" : "Not selected"
        item.button.accessibilityTraits = selected ? [.button, .selected] : .button
        guard item.badge.isHidden == selected || item.badge.alpha != (selected ? 1 : 0) else { return }
        // The face opens round the check as it comes, and closes as it goes:
        // one spring for both, from wherever an interrupted one had got to.
        let target = Self.checkCut(progress: selected ? 1 : 0)
        let from = item.cut.presentation()?.path ?? item.cut.path
        item.cut.path = target
        guard animated, !MotionPreference.reducesMotion else {
            item.cut.removeAllAnimations()
            item.badge.transform = .identity
            item.badge.alpha = selected ? 1 : 0
            item.badge.isHidden = !selected
            return
        }
        let morph = CASpringAnimation(keyPath: "path")
        morph.fromValue = from
        morph.toValue = target
        morph.stiffness = Self.checkSpringStiffness
        morph.damping = 2 * sqrt(Self.checkSpringStiffness)
        morph.duration = morph.settlingDuration
        item.cut.add(morph, forKey: "cut")
        item.badge.isHidden = false
        UIView.animate(springDuration: morph.settlingDuration * 0.6, bounce: 0) {
            item.badge.transform = selected ? .identity : CGAffineTransform(scaleX: 0.01, y: 0.01)
            item.badge.alpha = selected ? 1 : 0
        } completion: { _ in
            guard item.badge.alpha == 0 else { return }
            item.badge.isHidden = true
        }
    }

    // MARK: - The check's cut

    /// The check's size, the gap the cut leaves round it, and its tips'
    /// rounding; the check sits on the face's edge, bottom trailing.
    private static let checkSide: CGFloat = 22
    private static let checkGap: CGFloat = 2.5
    private static let checkTipRadius: CGFloat = 3
    private static let checkSpringStiffness: CGFloat = 320

    /// The check's centre in the face: on its circle, at the bottom
    /// trailing diagonal.
    private static var checkCenter: CGPoint {
        let radius = Metrics.avatarDiameter / 2
        let offset = radius * cos(.pi / 4)
        return CGPoint(x: radius + offset, y: radius + offset)
    }

    /// The face's outline with the check's cut open to `progress`.
    private static func checkCut(progress: CGFloat) -> CGPath {
        FaceBadgeCut.path(
            diameter: Metrics.avatarDiameter, center: checkCenter, cutRadius: checkSide / 2 + checkGap,
            tipRadius: checkTipRadius, progress: progress
        )
    }

    #if DEBUG
    /// The faces wearing a check, in row order. Tests.
    var debugCheckedTargets: [ShareTarget] {
        checks.filter { !$0.value.badge.isHidden && $0.value.badge.alpha > 0 }.map(\.key)
    }
    #endif

    // MARK: - Items

    /// Search leads the row rather than trailing it: it is the only entry that
    /// reaches someone the graph didn't suggest, and it has to be findable
    /// without scrolling past a dozen faces to reach it.
    private func makeSearchItem() -> UIView {
        // Filled, not `.glass()`. Glass on a glass sheet has nothing distinct
        // to refract and renders as a bare glyph with no bubble at all —
        // verified here exactly as it was on the action chips. The neutral
        // fill also sits correctly beside the opaque avatars it leads.
        var configuration = UIButton.Configuration.filled()
        configuration.image = AppSymbol.search.image(AppSymbol.fixed(21))
        configuration.contentInsets = .zero
        configuration.cornerStyle = .capsule
        // Opaque for the reason the rest of this sheet documents: semantic
        // colours resolve translucent inside an iOS 26 sheet.
        configuration.baseBackgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(1)
        configuration.baseForegroundColor = .label
        let bubble = UIButton(configuration: configuration)
        bubble.isUserInteractionEnabled = false

        NSLayoutConstraint.activate([
            bubble.widthAnchor.constraint(equalToConstant: Metrics.avatarDiameter),
            bubble.heightAnchor.constraint(equalToConstant: Metrics.avatarDiameter)
        ])
        return makeColumnItem(
            top: bubble,
            title: "Search",
            accessibilityLabel: "Search profiles",
            action: { [weak self] in self?.onSearch?() }
        )
    }

    private func makeSkeletonItem() -> UIView {
        // `.fixed(r)`, not `.capsule`: capsule derives its radius in
        // `layoutSubviews` from the resolved height, and these bones render
        // square in the row's first frames. The diameter is a constant here,
        // so the radius can be stated up front and applied in the initializer.
        let bone = SkeletonBoneView(rounding: .fixed(Metrics.avatarDiameter / 2))
        let name = SkeletonBoneView(rounding: .fixed(4.5))
        // A stand-in for the caption's ink, not its box: sized to a plausible
        // first name so the row's rhythm survives the swap to real data.
        NSLayoutConstraint.activate([
            name.heightAnchor.constraint(equalToConstant: 9),
            name.widthAnchor.constraint(equalToConstant: 40)
        ])
        let column = UIStackView(arrangedSubviews: [bone, name])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Spacing.sm
        column.isUserInteractionEnabled = false

        let container = UIView()
        column.pin(to: container)
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: Metrics.itemWidth),
            bone.widthAnchor.constraint(equalToConstant: Metrics.avatarDiameter),
            bone.heightAnchor.constraint(equalToConstant: Metrics.avatarDiameter)
        ])
        return container
    }

    private func makeItem(for target: ShareTarget) -> UIView {
        // The app's avatar (#1750): the picture — at once when the pipeline
        // has it, else its skeleton — and the initials only without one.
        // ONE letter (#811): this quick row's disc is large enough for one
        // at its weight, where two would have to shrink to fit. The share
        // card above it reads the same rule with two.
        let well = AvatarView(diameter: Metrics.avatarDiameter, size: .px256)
        well.isUserInteractionEnabled = false
        well.setMonogram(MonogramAvatarView.monogram(name: target.displayName, handle: "", maxLetters: 1))
        well.setPicture(target.avatarURL, pipeline: imagePipeline)

        let item = makeColumnItem(
            // First name only: at 72pt a full name truncates to nothing
            // readable, and the row is for recognition, not identification.
            // A group keeps its name: it has no first one.
            top: selects ? withCheck(well, for: target) : well,
            title: ShareSendWording.name(target),
            accessibilityLabel: selects ? target.displayName : "Send to \(target.displayName)",
            action: { [weak self] in self?.onSelect?(target) }
        )
        if let button = item as? UIButton, let check = checks[target] {
            checks[target] = (check.badge, button, check.cut)
            setSelected(selectedTargets.contains(target), for: target, animated: false)
        }
        return item
    }

    /// The face with its check (#2719): the brand's filled check on the
    /// face's edge, bottom trailing, set in a cut of the face whose tips are
    /// rounded (`FaceBadgeCut`; the owner 2026-12-05, as the map's row). Hidden
    /// until selected.
    private func withCheck(_ well: UIView, for target: ShareTarget) -> UIView {
        let side = Self.checkSide
        let badge = UIView()
        badge.isHidden = true
        badge.alpha = 0
        badge.isUserInteractionEnabled = false
        let cut = CAShapeLayer()
        cut.frame = CGRect(x: 0, y: 0, width: Metrics.avatarDiameter, height: Metrics.avatarDiameter)
        cut.path = Self.checkCut(progress: 0)
        well.layer.mask = cut
        let check = UIImageView(image: UIImage.symbol(named: "checkmark.circle.fill"))
        check.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: side, weight: .regular)
        check.tintColor = Palette.tint
        check.contentMode = .center
        let face = UIView()
        face.isUserInteractionEnabled = false
        face.addSubview(well)
        face.addSubview(badge)
        badge.addSubview(check)
        for view in [well, badge, check] { view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            well.topAnchor.constraint(equalTo: face.topAnchor),
            well.bottomAnchor.constraint(equalTo: face.bottomAnchor),
            well.leadingAnchor.constraint(equalTo: face.leadingAnchor),
            well.trailingAnchor.constraint(equalTo: face.trailingAnchor),
            badge.widthAnchor.constraint(equalToConstant: side),
            badge.heightAnchor.constraint(equalToConstant: side),
            badge.centerXAnchor.constraint(equalTo: well.leadingAnchor, constant: Self.checkCenter.x),
            badge.centerYAnchor.constraint(equalTo: well.topAnchor, constant: Self.checkCenter.y),
            check.centerXAnchor.constraint(equalTo: badge.centerXAnchor),
            check.centerYAnchor.constraint(equalTo: badge.centerYAnchor)
        ])
        checks[target] = (badge, UIButton(), cut)
        return face
    }

    /// The shared shape of every live item: something round on top, a caption
    /// under it, and a button over the whole column so the caption is as
    /// tappable as the circle.
    private func makeColumnItem(
        top: UIView, title: String, accessibilityLabel: String, action: @escaping () -> Void
    ) -> UIView {
        let name = UILabel()
        name.text = title
        name.font = .appFont(forTextStyle: .caption1)
        name.adjustsFontForContentSizeCategory = true
        name.textColor = .label
        name.textAlignment = .center
        name.numberOfLines = 1
        name.lineBreakMode = .byTruncatingTail

        let column = UIStackView(arrangedSubviews: [top, name])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = Spacing.sm
        column.isUserInteractionEnabled = false

        let button = UIButton(type: .system)
        button.accessibilityLabel = accessibilityLabel
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        button.configurationUpdateHandler = { [weak column] button in
            column?.alpha = button.isHighlighted ? 0.55 : 1
        }
        column.pin(to: button)
        button.widthAnchor.constraint(equalToConstant: Metrics.itemWidth).isActive = true
        return button
    }
}
