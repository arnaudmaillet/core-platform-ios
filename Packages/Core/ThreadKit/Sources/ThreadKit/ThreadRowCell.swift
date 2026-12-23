import DesignSystem
import MediaCore
import MediaUI
import UIKit
import VoiceKitUI

/// A comment row that can be LIFTED into a context menu — the cell a
/// conversation's messages and a text post's resting comments share.
///
/// The same `CommentRowView` as `CommentCell`, at the same insets, so the
/// stream reads identically. The row draws everything a message and a comment
/// have in common — avatar, name, the time or the loader in its place, the
/// content — and its `variant` says which it is (#920). What this cell adds is
/// what a lift needs:
///  - the row carries NO menu interaction of its own — the stream's
///    `ThreadRowContextMenu` owns the long press, once, for every row;
///  - a clear LIFT PLATE stands behind the row, outset by the platter's
///    padding, so the preview has room around the text and its bounds ARE the
///    lifted shape (see `LiftedPreview` for why that must hold);
///  - an optional quote on the row's header line, right of the time, for a
///    reply in a conversation (#753);
///  - an optional photo or video under it, for a conversation's media
///    message (#681);
///  - an optional shared post under it (#2720);
///  - its place in a conversation's run (#3029, `setRun`).
public final class ThreadRowCell: UICollectionViewCell {
    /// The platter's margin around the row's content when lifted.
    public static let liftPadding: CGFloat = Spacing.sm
    public static let liftCornerRadius: CGFloat = 16
    /// The gap under a row whose run goes on (#3029): tight, so a run reads
    /// as one block. Between runs, and under every comment, `Spacing.lg`.
    public static let runSpacing: CGFloat = Spacing.xs
    public static let rowSpacing: CGFloat = Spacing.lg

    public let row = CommentRowView(installsContextMenu: false)
    /// A media message's photo or video (#681); hidden otherwise.
    public let mediaView = ThreadMediaView()
    /// A shared post (#2720); hidden otherwise.
    public let postView = ThreadSharedPostView()
    /// A voice message (#2104); hidden otherwise.
    public let voiceView = ThreadVoiceView.thread()
    private let liftPlate = UIView()
    private let quoteView = ThreadQuoteView(indented: false)
    private let stack = UIStackView()
    /// The plate's bottom: where the gap under the row is set (`setRun`).
    private var plateBottom: NSLayoutConstraint?
    /// The name line spoken for a run's row whose line is not drawn (#3029).
    private lazy var spokenHeader = SpokenHeaderElement(accessibilityContainer: liftPlate, label: row.headerTextLabel)
    /// Where the row stands in its run; `.alone` for every comment.
    public private(set) var runPosition: ThreadRunPosition = .alone

    private var selection: SelectableTextOverlay?

    /// The quote strip was tapped — the host scrolls to the original.
    public var onQuoteTap: (() -> Void)? {
        get { quoteView.onTap }
        set { quoteView.onTap = newValue }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        liftPlate.backgroundColor = .clear
        liftPlate.layer.cornerRadius = Self.liftCornerRadius
        liftPlate.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(liftPlate)
        // A freshly dequeued row has no frame yet: its delivery animations lay
        // out the whole cell before they start.
        row.layoutHost = self

        quoteView.isHidden = true
        // On the header line, right of the time (#753, the owner's call
        // 2026-10-09) — not a line of its own above the row.
        row.installHeaderAccessory(quoteView)
        for part in [row, mediaView, postView, voiceView] as [UIView] { stack.addArrangedSubview(part) }
        stack.axis = .vertical
        stack.spacing = Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        liftPlate.addSubview(stack)
        // A swipe on any of the message answers it (#3043): the row's swipe,
        // moving the whole plate.
        row.attachReplySwipe(to: contentView, moving: liftPlate)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: ThreadRowCell, _: UITraitCollection) in
            if cell.tucksVoice { cell.placeVoice() }
        }

        // The plate hangs OUTSIDE the content view by the padding on every side
        // but the bottom, where it stops short of the inter-row breathing — so
        // the row's own frame lands exactly where `CommentCell` puts it, and
        // only the lift sees the margin.
        let pad = Self.liftPadding
        let plateBottom = liftPlate.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.rowSpacing + pad)
        self.plateBottom = plateBottom
        NSLayoutConstraint.activate([
            liftPlate.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: -pad),
            liftPlate.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: pad),
            liftPlate.topAnchor.constraint(equalTo: contentView.topAnchor, constant: -pad),
            plateBottom,
            stack.leadingAnchor.constraint(equalTo: liftPlate.leadingAnchor, constant: pad),
            stack.trailingAnchor.constraint(equalTo: liftPlate.trailingAnchor, constant: -pad),
            stack.topAnchor.constraint(equalTo: liftPlate.topAnchor, constant: pad),
            stack.bottomAnchor.constraint(equalTo: liftPlate.bottomAnchor, constant: -pad),
        ])
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Measured at the layout's width (`fittedAtLayoutWidth`): a message or a
    /// comment's body never keeps a height measured too wide.
    public override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        fittedAtLayoutWidth(layoutAttributes) ?? super.preferredLayoutAttributesFitting(layoutAttributes)
    }

    public override func prepareForReuse() {
        super.prepareForReuse()
        // Back to a comment, with nothing pending — see the row's own.
        row.prepareForReuse()
        setRun(.alone)
        accessibilityValue = nil
        endTextSelection()
        setQuote(nil)
        mediaView.configure(nil, delivery: .sent, pipeline: nil)
        mediaView.onTap = nil
        postView.configure(nil, pipeline: nil)
        postView.onOpen = nil
        postView.onOpenPage = nil
        postView.onOpenAuthor = nil
        postView.onCoverLoaded = nil
        // Never another message's progress (#2104).
        voiceView.configure(nil)
        voiceView.onPlayTap = nil
        voiceView.onSeek = nil
        voiceView.onSpeedTap = nil
        voiceView.onRetry = nil
        liftPlate.layer.removeAllAnimations()
        liftPlate.backgroundColor = .clear
        // An arrival or a departure in flight does not follow the cell.
        contentView.layer.removeAllAnimations()
        row.layer.removeAllAnimations()
        contentView.transform = .identity
        contentView.alpha = 1
    }

    // MARK: - Delivery (#719)

    /// What the row says of its delivery now; nil for a delivered or someone
    /// else's message. Internal for tests.
    public var delivery: ConversationThreadDelivery? {
        switch row.delivery {
        case .sending: .sending
        case .failed: .failed
        case nil: nil
        }
    }

    /// The message's delivery state, drawn by the row in its time's place: a
    /// spinner while on its way, a red mark when it failed (tap to retry), the
    /// time once delivered. Text rows only — a photo or video draws its own
    /// (`ThreadMediaView`). `time`: what the line will say once delivered.
    ///
    /// ⚠️ ALWAYS AT FULL INK (#919, the owner's call 2026-10-11). A pending
    /// message used to be drawn faded until it was sent; the spinner standing
    /// in for the time is now the only sign it is on its way.
    /// How long a send may take before its loader shows — the conversation's
    /// `sendingLoaderDelay`; zero shows it at once.
    public var loaderDelay: TimeInterval = 0

    public func setDelivery(_ delivery: ConversationThreadDelivery?, time: String? = nil) {
        let awaiting: CommentRowView.Delivery? = switch delivery {
        case .sending: .sending
        case .failed: .failed
        case .sent, nil: nil
        }
        row.loaderDelay = loaderDelay
        row.setDelivery(awaiting, time: time)
        accessibilityValue = switch delivery {
        case .sending: "Sending"
        case .failed: "Not sent. Tap to try again."
        default: nil
        }
    }

    /// Delivered: the spinner scales out and the time bounces in in its place
    /// (#725) — see `CommentRowView.playDelivered`.
    public func playDelivered(revealing time: String, carryingSpinner: Bool = true) {
        row.playDelivered(revealing: time, carryingSpinner: carryingSpinner)
        accessibilityValue = nil
    }

    /// Internal for tests — the row's.
    public var isBouncingInSpinner: Bool { row.isBouncingInSpinner }
    public var isScalingOutSpinner: Bool { row.isScalingOutSpinner }
    public var isBouncingInTime: Bool { row.isBouncingInTime }
    public var sendingSpinnerView: AppLoaderView { row.sendingSpinnerView }
    public var debugHeaderWidthFloor: CGFloat { row.debugHeaderWidthFloor }

    // MARK: - Arrival and departure (#920)

    /// How long a message's arrival takes to land — a delivery that comes back
    /// sooner waits for it (`ConversationThreadViewController`).
    public static let arrivalDuration = CommentRowView.Variant.message.effect.appearDuration

    /// How long a delivery takes to play — the loader out, then the time in —
    /// which a delivered row's swap waits for too.
    public static var deliveryRevealDuration: TimeInterval { CommentRowView.deliveryRevealDuration }

    /// The row arrives with its effect (#920): a message rises in from the
    /// composer, a comment bounces in.
    public func playArrival() {
        row.playAppear(in: contentView)
    }

    /// The row leaves with its effect; the host removes it in `completion`.
    public func playDeparture(completion: @escaping () -> Void) {
        row.playDisappear(in: contentView, completion: completion)
    }

    // MARK: - The run (#3029)

    /// Places the row in its conversation's run. The first row draws the face
    /// and the name line; the others draw neither, their content at the
    /// text's leading edge, and a row with nothing but a photo, a voice or a
    /// shared post leaves the row out, so that content stands at the top.
    /// Under a row whose run goes on, the gap is the run's.
    ///
    /// Call it LAST in a configure: whether the row has anything to draw is
    /// read from what it was configured with.
    public func setRun(_ position: ThreadRunPosition) {
        runPosition = position
        row.setRunHeader(shown: position.drawsHeader)
        row.isHidden = !position.drawsHeader && !row.drawsContentBelowHeader
        let gap = position.isFollowedInRun ? Self.runSpacing : Self.rowSpacing
        plateBottom?.constant = Self.liftPadding - gap
        // Grouping is visual only: VoiceOver still hears who wrote the
        // message and when, before what it says.
        liftPlate.accessibilityElements = position.drawsHeader ? nil : [spokenHeader, stack]
    }

    /// What VoiceOver reads first on a run's row whose name line is not
    /// drawn, nil on a row that draws it. Tests.
    public var spokenRunHeader: String? {
        runPosition.drawsHeader ? nil : spokenHeader.accessibilityLabel
    }

    // MARK: - Quote

    /// A voice message stands right under the name line, beside the avatar,
    /// where a body would be — not under the avatar (the owner's device
    /// check, 2026-11-06: too far from the name). A shared post with no words
    /// too (the owner 2026-12-05, #2742: a wide gap under the name).
    public var tucksVoice = false {
        didSet {
            guard tucksVoice != oldValue else { return }
            placeVoice()
        }
    }

    private func placeVoice() {
        stack.setCustomSpacing(
            tucksVoice
                ? CommentRowView.nameLineHeight(for: traitCollection) + Spacing.xs
                    - CommentRowView.avatarSize(for: traitCollection)
                : UIStackView.spacingUseDefault,
            after: row
        )
    }

    /// Shows (or, with nil, hides) the message this one answers — with a
    /// small `cover` when it is a shared post's (#2720).
    public func setQuote(
        _ quote: (author: String, snippet: String)?, cover: URL? = nil, pipeline: ImagePipeline? = nil
    ) {
        quoteView.isHidden = quote == nil
        if let quote {
            quoteView.configure(author: quote.author, snippet: quote.snippet, cover: cover, pipeline: pipeline)
        }
        if quote == nil { onQuoteTap = nil }
    }

    // MARK: - The lift

    /// What the context menu lifts: the plate, with the platter's own fill.
    public func liftPreview() -> UITargetedPreview {
        LiftedPreview.targeted(
            view: liftPlate,
            cornerRadius: Self.liftCornerRadius,
            platterColor: .secondarySystemBackground
        )
    }

    /// Whether `point` (cell coordinates) lands on the row's lifted shape.
    public func liftContains(_ point: CGPoint) -> Bool {
        liftPlate.convert(liftPlate.bounds, to: self).contains(point)
    }

    /// A brief wash over the row — where a quote tap lands: held `hold`
    /// seconds, then faded over `fade`.
    public func flash(hold: TimeInterval = 0.25, fade: TimeInterval = 0.6) {
        liftPlate.backgroundColor = .tertiarySystemFill
        UIView.animate(withDuration: fade, delay: hold, options: [.allowUserInteraction]) {
            self.liftPlate.backgroundColor = .clear
        }
    }

    // MARK: - Select Text

    public func beginTextSelection() {
        let overlay = selection ?? SelectableTextOverlay(label: row.bodyTextLabel, host: row)
        selection = overlay
        overlay.begin()
    }

    public func endTextSelection() {
        selection?.end()
    }

    /// Whether a touch on `view` belongs to the selection in progress.
    public func selectionContains(_ view: UIView?) -> Bool {
        selection?.contains(view) ?? false
    }
}

/// The name line of a run's row, spoken where it is not drawn (#3029): read
/// live from the row's header label, which the row configures as ever, and
/// standing where the line would.
private final class SpokenHeaderElement: UIAccessibilityElement {
    private weak var label: UILabel?

    init(accessibilityContainer container: UIView, label: UILabel) {
        self.label = label
        super.init(accessibilityContainer: container)
        accessibilityTraits = .staticText
    }

    override var accessibilityLabel: String? {
        get { label?.accessibilityLabel ?? label?.text }
        set { _ = newValue }
    }

    override var accessibilityFrame: CGRect {
        get {
            guard let container = accessibilityContainer as? UIView else { return .zero }
            let pad = ThreadRowCell.liftPadding
            let column = CommentRowView.avatarSize(for: container.traitCollection) + CommentRowView.avatarGap
            let line = CGRect(
                x: pad + column, y: pad,
                width: max(container.bounds.width - 2 * pad - column, 1),
                height: CommentRowView.nameLineHeight(for: container.traitCollection)
            )
            return UIAccessibility.convertToScreenCoordinates(line, in: container)
        }
        set { _ = newValue }
    }
}

/// What a reply answers: `▎Ava  Are you around?` — quiet, and a tap target
/// that takes the reader to the original. On a conversation's row it rides
/// the header line, right of the time (#753, `indented: false`); indented,
/// it is a line of its own at the row's text column.
public final class ThreadQuoteView: UIView {
    public var onTap: (() -> Void)?

    private let bar = UIView()
    private let label = UILabel()
    /// A shared post's cover, before the snippet (#2720).
    private let coverView = UIImageView()
    private lazy var cover = CoverSlot(view: coverView, size: .px64)
    private let line = UIStackView()
    /// The indent to the row's text column, which moves with the avatar's
    /// type-driven size.
    private var barLeading: NSLayoutConstraint?

    public init(indented: Bool = true) {
        super.init(frame: .zero)
        bar.backgroundColor = .tertiaryLabel
        bar.layer.cornerRadius = 1
        bar.translatesAutoresizingMaskIntoConstraints = false
        label.font = .appFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .secondaryLabel
        label.numberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        coverView.contentMode = .scaleAspectFill
        coverView.clipsToBounds = true
        coverView.layer.cornerRadius = 3
        coverView.layer.cornerCurve = .continuous
        coverView.isHidden = true
        for view in [coverView, label] as [UIView] { line.addArrangedSubview(view) }
        line.axis = .horizontal
        line.alignment = .center
        line.spacing = Spacing.xs
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        addSubview(line)
        let padding: CGFloat = indented ? 2 : 0
        let leading = bar.leadingAnchor.constraint(
            equalTo: leadingAnchor, constant: indented ? CommentRowView.avatarSize + CommentRowView.avatarGap : 0
        )
        barLeading = leading
        if indented {
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (quote: ThreadQuoteView, _: UITraitCollection) in
                quote.barLeading?.constant = CommentRowView.avatarSize(for: quote.traitCollection) + CommentRowView.avatarGap
            }
        }
        // Inline, the label IS the view's width, so a stack can stretch or
        // truncate it; indented, it hugs its text within the line.
        label.setContentHuggingPriority(UILayoutPriority(249), for: .horizontal)
        label.setContentCompressionResistancePriority(UILayoutPriority(700), for: .horizontal)
        NSLayoutConstraint.activate([
            leading,
            bar.widthAnchor.constraint(equalToConstant: 2),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            line.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: Spacing.sm),
            indented
                ? line.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor)
                : line.trailingAnchor.constraint(equalTo: trailingAnchor),
            // Inline, no padding: the header line keeps the height it has
            // without a quote.
            line.topAnchor.constraint(equalTo: topAnchor, constant: padding),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
            coverView.widthAnchor.constraint(equalToConstant: Self.coverSide),
            coverView.heightAnchor.constraint(equalToConstant: Self.coverSide),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A shared post's cover: the header line's height, no taller.
    static let coverSide: CGFloat = 16

    public func configure(
        author: String, snippet: String, cover coverURL: URL? = nil, pipeline: ImagePipeline? = nil
    ) {
        coverView.isHidden = coverURL == nil
        if let coverURL { cover.load(coverURL, pipeline: pipeline, item: coverURL) } else { cover.reset() }
        let text = NSMutableAttributedString(
            string: author,
            attributes: [.font: UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold)]
        )
        text.append(NSAttributedString(string: "  \(snippet)"))
        label.attributedText = text
        accessibilityLabel = "Replying to \(author): \(snippet)"
    }

    @objc private func tapped() { onTap?() }

    #if DEBUG
    /// Whether a shared post's cover stands before the snippet. Tests.
    public var debugShowsCover: Bool { !coverView.isHidden }
    #endif
}

#if DEBUG
public extension ThreadRowCell {
    /// The quote's own: shown, and wearing a shared post's cover. Tests.
    var debugQuoteShowsCover: Bool { !quoteView.isHidden && quoteView.debugShowsCover }
}
#endif
