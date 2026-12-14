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

/// The heard post's pill (#2925, `-map-mvp`): one glass line under the
/// heard face — `avatar · first name · age · reason` ("Léa · 2h · New"),
/// four items at most, read at a glance. A tap on the name opens the
/// profile, anywhere else the post.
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
    private(set) var content: Content?

    static let height: CGFloat = 32
    static let avatarSide: CGFloat = 20

    private let glass = UIVisualEffectView(effect: {
        let glass = UIGlassEffect(style: .regular)
        glass.isInteractive = true
        return glass
    }())
    private let avatar = AvatarView(diameter: MapHeardPillView.avatarSide, size: .avatar)
    private let nameLabel = UILabel()
    private let detailLabel = UILabel()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        glass.cornerConfiguration = .capsule()
        addSubview(glass)
        glass.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = .scaledFont(forTextStyle: .subheadline, weight: .semibold, maximumPointSize: 20)
        nameLabel.textColor = .label
        detailLabel.font = .scaledFont(forTextStyle: .subheadline, weight: .regular, maximumPointSize: 20)
        detailLabel.textColor = .secondaryLabel
        for label in [nameLabel, detailLabel] {
            label.adjustsFontForContentSizeCategory = false
            label.numberOfLines = 1
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        stack.isUserInteractionEnabled = false
        stack.addArrangedSubview(avatar)
        stack.addArrangedSubview(nameLabel)
        stack.addArrangedSubview(detailLabel)
        glass.contentView.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: glass.contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: Self.avatarSide),
            avatar.heightAnchor.constraint(equalToConstant: Self.avatarSide)
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        isAccessibilityElement = false
        nameLabel.isAccessibilityElement = false
        detailLabel.isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `content`, the avatar from `pipeline`.
    func show(_ content: Content, pipeline: ImagePipeline?) {
        guard content != self.content else { return }
        self.content = content
        nameLabel.text = content.name
        detailLabel.text = Self.detail(age: content.age, reason: content.reason)
        if let url = content.avatarURL {
            avatar.setPicture(url, pipeline: pipeline)
        } else {
            avatar.setMonogram(String(content.name.prefix(1)).uppercased())
        }
        // Two doors, as two buttons for VoiceOver: the face's own element
        // says who, when and why (#2925).
        accessibilityElements = [profileElement(content.name), postElement()]
        invalidateIntrinsicContentSize()
    }

    /// The line after the name: "· 2h · New".
    nonisolated static func detail(age: String?, reason: MapHeardReason) -> String {
        ([age].compactMap { $0 } + [reason.title]).map { "· " + $0 }.joined(separator: " ")
    }

    /// Its width for its content, at most `limit`.
    func fittingWidth(limit: CGFloat) -> CGFloat {
        let fitted = stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width + 18
        return min(limit, ceil(fitted))
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: stack)
        let name = avatar.frame.union(nameLabel.frame).insetBy(dx: -4, dy: -8)
        if name.contains(point) { onOpenProfile?() } else { onOpenPost?() }
    }

    private func profileElement(_ name: String) -> UIAccessibilityElement {
        let element = PillElement(accessibilityContainer: self) { [weak self] in self?.onOpenProfile?() }
        element.accessibilityLabel = name
        element.accessibilityHint = "Opens their profile"
        element.accessibilityTraits = .button
        element.accessibilityFrameInContainerSpace = avatar.frame.union(nameLabel.frame)
            .offsetBy(dx: stack.frame.minX, dy: stack.frame.minY)
        return element
    }

    private func postElement() -> UIAccessibilityElement {
        let element = PillElement(accessibilityContainer: self) { [weak self] in self?.onOpenPost?() }
        element.accessibilityLabel = detailLabel.text.map { String($0.dropFirst(2)) }
        element.accessibilityHint = "Opens the post"
        element.accessibilityTraits = .button
        element.accessibilityFrameInContainerSpace = bounds
        return element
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
