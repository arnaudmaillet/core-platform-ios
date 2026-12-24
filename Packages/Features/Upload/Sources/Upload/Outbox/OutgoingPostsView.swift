import DesignSystem
import UIKit
import UploadInterface

/// The card at the top of the author's own posts (#3107): one row a post on its
/// way, or one that did not go.
///
/// ```
/// ┌──────────────────────────────┐
/// │ ▣  Posting… 40%              │
/// │    ▬▬▬▬▬▬▬▬───────────       │
/// ├──────────────────────────────┤
/// │ ▣  Couldn't post           ⚠︎ │
/// │    You're offline.           │
/// └──────────────────────────────┘
/// ```
///
/// A row's tap opens its menu: Cancel on the way; Retry, Edit and Delete after,
/// without Retry where only a change can help (`OutgoingPost.canRetry`).
/// The menu says where the post is, or why it did not go.
final class OutgoingPostsView: UIView, OutgoingPostsCard {
    var onHeightChange: (() -> Void)?

    private let outgoing: any OutgoingPostsHandling
    private let actions: OutgoingPostActions
    private let card = UIView()
    private let stack = UIStackView()
    private var rows: [String: OutgoingPostRow] = [:]
    private var observation: AnyObject?

    init(outgoing: any OutgoingPostsHandling, actions: OutgoingPostActions) {
        self.outgoing = outgoing
        self.actions = actions
        super.init(frame: .zero)
        Surface.dressCard(card)
        card.clipsToBounds = true
        stack.axis = .vertical
        for (view, parent) in [(card, self), (stack, card)] as [(UIView, UIView)] {
            view.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(view)
        }
        // Not required at the foot: the host gives the height a turn after the
        // rows change.
        let foot = card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Spacing.sm)
        foot.priority = .init(999)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor, constant: Spacing.sm),
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.lg),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.lg),
            foot,
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
        ])
        observation = outgoing.observePosts { [weak self] in self?.render() }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: OutgoingPostsView, _) in
            view.onHeightChange?()
        }
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func height(forWidth width: CGFloat) -> CGFloat {
        guard !rows.isEmpty else { return 0 }
        return systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height.rounded(.up)
    }

    /// Rows are kept by post: a percent more moves a bar, and an open menu
    /// stays open.
    private func render() {
        let posts = outgoing.posts
        let before = rows.mapValues(\.isFailed)
        for (id, row) in rows where !posts.contains(where: { $0.id == id }) {
            row.removeFromSuperview()
            rows[id] = nil
        }
        for (index, post) in posts.enumerated() {
            let row = rows[post.id] ?? OutgoingPostRow(actions: actions)
            rows[post.id] = row
            row.show(post)
            if stack.arrangedSubviews.firstIndex(of: row) != index { stack.insertArrangedSubview(row, at: index) }
        }
        isHidden = posts.isEmpty
        // A failure's reason takes a line more than a bar.
        if rows.mapValues(\.isFailed) != before { onHeightChange?() }
    }

    #if DEBUG
    /// Internal for tests: the rows, in order.
    var debugRows: [OutgoingPostRow] { stack.arrangedSubviews.compactMap { $0 as? OutgoingPostRow } }
    #endif
}

/// What a row's menu does.
@MainActor
struct OutgoingPostActions {
    let cancel: (String) -> Void
    let retry: (String) -> Void
    /// Opens the draft, from the view the menu stood on.
    let edit: (String, UIView) -> Void
    let delete: (String, UIView) -> Void
}

/// One post: its cover, where it is, and its menu.
final class OutgoingPostRow: UIView {
    private(set) var isFailed = false
    private var post: OutgoingPost?
    private let actions: OutgoingPostActions
    private let cover = UIImageView()
    private let title = UILabel()
    private let detail = UILabel()
    private let bar = UIProgressView(progressViewStyle: .default)
    private let warning = UIImageView()
    /// Over the whole row: the row is the control.
    private let button = UIButton(type: .custom)
    private var shownCover: URL?

    init(actions: OutgoingPostActions) {
        self.actions = actions
        super.init(frame: .zero)
        cover.contentMode = .scaleAspectFill
        cover.clipsToBounds = true
        cover.backgroundColor = Surface.mediaGround
        cover.layer.cornerRadius = Self.coverRadius
        cover.layer.cornerCurve = .continuous
        title.font = .scaledFont(forTextStyle: .subheadline, weight: .semibold)
        title.adjustsFontForContentSizeCategory = true
        detail.font = .appFont(forTextStyle: .footnote)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = .secondaryLabel
        detail.numberOfLines = 0
        warning.image = UIImage.symbol(named: Warning.symbol)
        warning.tintColor = Warning.glyphTint
        warning.setContentHuggingPriority(.required, for: .horizontal)
        warning.setContentCompressionResistancePriority(.required, for: .horizontal)

        let words = UIStackView(arrangedSubviews: [title, detail, bar])
        words.axis = .vertical
        words.spacing = Spacing.xs
        let line = UIStackView(arrangedSubviews: [cover, words, warning])
        line.alignment = .center
        line.spacing = Spacing.md
        line.isUserInteractionEnabled = false
        for view in [line, button] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            cover.widthAnchor.constraint(equalToConstant: Self.coverSide),
            cover.heightAnchor.constraint(equalToConstant: Self.coverSide),
            line.topAnchor.constraint(equalTo: topAnchor, constant: Spacing.md),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Spacing.md),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.lg),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.lg),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        button.showsMenuAsPrimaryAction = true
        // Read as it opens: the share moves while nobody looks.
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.makeMenu() ?? [])
        }])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    #if DEBUG
    /// Internal for tests: what the row says.
    var debugTitle: String? { title.text }
    #endif

    private static let coverSide: CGFloat = 44
    private static let coverRadius: CGFloat = 8

    func show(_ post: OutgoingPost) {
        self.post = post
        if shownCover != post.coverURL || cover.image == nil { drawCover(of: post) }
        switch post.phase {
        case .posting(let share):
            isFailed = false
            title.text = Self.title(posting: share)
            bar.setProgress(Float(share), animated: window != nil)
        case .waiting(let share):
            isFailed = false
            title.text = "Waiting for network"
            bar.setProgress(Float(share), animated: false)
        case .failed(let why):
            isFailed = true
            title.text = "Couldn't post"
            detail.text = why
        }
        bar.isHidden = isFailed
        detail.isHidden = !isFailed
        warning.isHidden = !isFailed
        button.accessibilityLabel = [title.text, isFailed ? detail.text : nil, post.itemsText, post.text]
            .compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private func drawCover(of post: OutgoingPost) {
        shownCover = post.coverURL
        // A small JPEG of the draft's own; it may land after the row.
        cover.image = UIImage(contentsOfFile: post.coverURL.path)
        cover.contentMode = .scaleAspectFill
        guard cover.image == nil else { return }
        cover.contentMode = .center
        cover.tintColor = .secondaryLabel
        switch post.kind {
        case .media: break
        case .text: cover.image = AppSymbol.alignLeft.image(role: .mark)
        case .voice: cover.image = AppSymbol.mic.image(role: .mark)
        }
    }

    static func title(posting share: Double) -> String {
        "Posting\u{2026} \(Int((share * 100).rounded()))%"
    }

    func makeMenu() -> [UIMenuElement] {
        guard let post else { return [] }
        let id = post.id
        switch post.phase {
        case .posting, .waiting:
            let cancel = UIAction(
                title: "Cancel Post", subtitle: post.canCancel ? "It goes to your drafts" : "It is almost out",
                image: AppSymbol.closeMark.image(role: .control),
                attributes: post.canCancel ? .destructive : .disabled
            ) { [actions] _ in actions.cancel(id) }
            return [UIMenu(title: post.itemsText, options: .displayInline, children: [cancel])]
        case .failed(let why):
            let retry = UIAction(title: "Retry", image: AppSymbol.refreshArrow.image(role: .control)) { [actions] _ in
                actions.retry(id)
            }
            return [UIMenu(title: why, options: .displayInline, children: (post.canRetry ? [retry] : []) + [
                UIAction(title: "Edit", image: AppSymbol.edit.image(role: .control)) { [actions, weak self] _ in
                    if let self { actions.edit(id, self) }
                },
                UIAction(
                    title: "Delete", image: AppSymbol.trash.image(role: .control), attributes: .destructive
                ) { [actions, weak self] _ in
                    if let self { actions.delete(id, self) }
                },
            ])]
        }
    }
}
