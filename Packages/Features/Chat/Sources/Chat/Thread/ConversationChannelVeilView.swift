import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// What a channel's thread shows in its history's place while the viewer
/// can't read it (#3053): placeholder messages — the thread sharp, only each
/// message's content blurred (the owner, 2026-12-21) — and the channel's
/// card centred over them.
///
/// ⚠️ THE PLACEHOLDERS ARE NEVER THE CHANNEL'S MESSAGES. A blur protects
/// nothing if the text is on the device: the rows come from their index
/// alone (`ChannelVeilPlaceholders`), their words are filler, their days and
/// times fictitious, the history is never read for this viewer
/// (`ConversationThreadDriver.historyHeld`), and VoiceOver skips them. The
/// card is one element, read before the bottom bar's button.
///
/// The host lays the card's room out (`cardArea`): between the top bar and
/// the bottom bar, above the keyboard — the card stays centred in it as the
/// bars change height.
final class ConversationChannelVeilView: UIView {
    /// The room the card is centred in; the host bounds its top and bottom.
    let cardArea = UILayoutGuide()
    /// The host's bound over its bottom bar, while one shows.
    var barLimit: NSLayoutConstraint?

    private let placeholders = ChannelVeilPlaceholdersView()
    private let card = UIView()
    private let stack = UIStackView()
    private let photo = AvatarView(diameter: Metrics.photo, size: .avatar)
    private let nameLabel = UILabel()
    private let countLabel = UILabel()
    private let descriptionLabel = UILabel()
    private let divider = UIView()
    private let pitchRow = UIStackView()
    private let pitchFace = AvatarView(diameter: Metrics.pitchFace, size: .avatar)
    private let pitchLabel = UILabel()
    private let noteLabel = UILabel()
    private var pipeline: ImagePipeline?

    /// The card shown, nil while none is.
    private(set) var shown: ConversationChannelCard?

    enum Metrics {
        static let photo: CGFloat = 56
        static let pitchFace: CGFloat = 20
        static let cardMaxWidth: CGFloat = 340
        /// The card's margin from the screen's sides, and from its room's
        /// top and bottom.
        static let margin: CGFloat = Spacing.xl
        /// The longest a description runs, and the author's line (#3053:
        /// truncated to 3 lines at most).
        static let descriptionLines = 4
        static let pitchLines = 3
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The words wrap at the card's width: a centred stack measured them
        // on one line, truncated, before it knew it.
        let width = stack.bounds.width
        let labels = [nameLabel, descriptionLabel, noteLabel]
        guard width > 0, labels.contains(where: { $0.preferredMaxLayoutWidth != width }) else { return }
        for label in labels { label.preferredMaxLayoutWidth = width }
        pitchLabel.preferredMaxLayoutWidth = max(0, width - Metrics.pitchFace - Spacing.sm)
        super.layoutSubviews()
    }

    // MARK: - Showing

    /// Draws `card` — the placeholders under it only where there is a
    /// history to stand for (`ConversationChannelCard.history`).
    func show(_ card: ConversationChannelCard, pipeline: ImagePipeline?) {
        self.pipeline = pipeline
        shown = card
        placeholders.isHidden = card.history != .placeholders
        placeholders.show(name: card.name, photoURL: card.photoURL, pipeline: pipeline)

        photo.isHidden = card.subtitle == nil
        photo.setMonogram(MonogramAvatarView.monogram(name: card.name, handle: ""))
        photo.setPicture(card.photoURL, pipeline: pipeline)
        nameLabel.text = card.name
        countLabel.text = card.subtitle
        countLabel.isHidden = card.subtitle == nil

        descriptionLabel.isHidden = true
        divider.isHidden = true
        pitchRow.isHidden = true
        noteLabel.isHidden = true
        switch card.body {
        case .pitch(let description, let pitch):
            descriptionLabel.text = description
            descriptionLabel.isHidden = description.isEmpty
            if let pitch {
                pitchLabel.text = pitch.line
                pitchFace.setMonogram(MonogramAvatarView.monogram(name: pitch.authorName, handle: ""))
                pitchFace.setPicture(pitch.authorAvatarURL, pipeline: pipeline)
                pitchRow.isHidden = false
                divider.isHidden = description.isEmpty
            }
        case .requested:
            noteLabel.text = ConversationChannelCard.requestedNote
            noteLabel.isHidden = false
        case .unavailable(let words):
            noteLabel.text = words
            noteLabel.isHidden = false
        }
        self.card.accessibilityLabel = card.accessibilityLabel
    }

    /// The veil leaves in place (#3053): a fade of at most 0.3 s, the card
    /// settling back a little as it goes — a plain cross-fade under Reduce
    /// Motion. `completion` runs once it is gone.
    func fadeOut(animated: Bool, completion: @escaping () -> Void) {
        guard animated else {
            alpha = 0
            completion()
            return
        }
        let moves = !MotionPreference.reducesMotion
        UIView.animate(
            withDuration: Self.fadeDuration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            self.alpha = 0
            if moves { self.card.transform = CGAffineTransform(scaleX: 0.96, y: 0.96) }
        } completion: { _ in
            self.card.transform = .identity
            completion()
        }
    }

    /// The fade's length: the issue's ceiling (#3053).
    static let fadeDuration: TimeInterval = 0.3

    // MARK: - Building

    private func build() {
        addLayoutGuide(cardArea)
        // The thread's rows stand where its messages would: down to the
        // bottom bar (the room the card's area keeps above it), the oldest
        // running up to the top bar, faded under its edge.
        addSubview(placeholders)
        placeholders.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            placeholders.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            placeholders.leadingAnchor.constraint(equalTo: leadingAnchor),
            placeholders.trailingAnchor.constraint(equalTo: trailingAnchor),
            placeholders.bottomAnchor.constraint(equalTo: cardArea.bottomAnchor, constant: Metrics.margin),
        ])

        // Its own ground and a shadow lift the card off the sharp rows.
        Surface.dressCard(card)
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.14
        card.layer.shadowRadius = 24
        card.layer.shadowOffset = CGSize(width: 0, height: 6)
        card.isAccessibilityElement = true
        card.accessibilityTraits = .staticText
        addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false

        configure(nameLabel, style: .headline, weight: .semibold, color: .label, lines: 2)
        configure(countLabel, style: .footnote, color: .secondaryLabel, lines: 1)
        configure(descriptionLabel, style: .subheadline, color: .label, lines: Metrics.descriptionLines)
        configure(noteLabel, style: .subheadline, color: .label, lines: 0)
        configure(pitchLabel, style: .footnote, color: .secondaryLabel, lines: Metrics.pitchLines)
        pitchLabel.textAlignment = .natural
        divider.backgroundColor = .separator

        pitchRow.axis = .horizontal
        pitchRow.alignment = .top
        pitchRow.spacing = Spacing.sm
        pitchRow.addArrangedSubview(pitchFace)
        pitchRow.addArrangedSubview(pitchLabel)

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Spacing.xs
        for view in [photo, nameLabel, countLabel, descriptionLabel, noteLabel, divider, pitchRow] as [UIView] {
            stack.addArrangedSubview(view)
        }
        stack.setCustomSpacing(Spacing.sm, after: photo)
        stack.setCustomSpacing(Spacing.sm, after: countLabel)
        stack.setCustomSpacing(Spacing.md, after: descriptionLabel)
        stack.setCustomSpacing(Spacing.md, after: divider)
        card.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Centred in its room, as wide as the screen lets it be up to its
        // cap; never past the room's edges — the labels give first.
        let centred = card.centerYAnchor.constraint(equalTo: cardArea.centerYAnchor)
        centred.priority = .defaultHigh
        let wide = card.widthAnchor.constraint(equalToConstant: Metrics.cardMaxWidth)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            centred, wide,
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Metrics.margin),
            card.topAnchor.constraint(greaterThanOrEqualTo: cardArea.topAnchor),
            card.bottomAnchor.constraint(lessThanOrEqualTo: cardArea.bottomAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: Spacing.lg),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Spacing.lg),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Spacing.lg),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Spacing.lg),
            photo.widthAnchor.constraint(equalToConstant: Metrics.photo),
            photo.heightAnchor.constraint(equalToConstant: Metrics.photo),
            pitchFace.widthAnchor.constraint(equalToConstant: Metrics.pitchFace),
            pitchFace.heightAnchor.constraint(equalToConstant: Metrics.pitchFace),
            divider.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)),
            divider.widthAnchor.constraint(equalTo: stack.widthAnchor),
            // The words take the card's width, so they wrap rather than
            // run off it on one line.
            pitchRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            descriptionLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            noteLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            nameLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func configure(
        _ label: UILabel, style: UIFont.TextStyle, weight: UIFont.Weight? = nil, color: UIColor, lines: Int
    ) {
        label.font = weight.map { UIFont.scaledFont(forTextStyle: style, weight: $0) } ?? .appFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = lines
        // Past the room's edges (required), the words give, truncated.
        label.lineBreakMode = .byTruncatingTail
    }

    #if DEBUG
    /// The card's frame, in the veil's space. Tests.
    var debugCardFrame: CGRect { card.frame }
    /// What the card reads to VoiceOver. Tests.
    var debugCardAccessibilityLabel: String? { card.accessibilityLabel }
    /// How many lines the description stands on. Tests.
    var debugDescriptionLines: Int {
        let line = descriptionLabel.font.lineHeight
        return line > 0 ? Int((descriptionLabel.bounds.height / line).rounded()) : 0
    }
    /// The description's height, width and its lines. Tests.
    var debugDescriptionFrame: CGRect { descriptionLabel.frame }
    /// The author's line, nil while hidden. Tests.
    var debugPitchLine: String? { pitchRow.isHidden ? nil : pitchLabel.text }
    /// The note, nil while hidden. Tests.
    var debugNote: String? { noteLabel.isHidden ? nil : noteLabel.text }
    /// Whether the placeholders are drawn. Tests.
    var debugDrawsPlaceholders: Bool { !placeholders.isHidden }
    /// The placeholders, for what they show. Tests.
    var debugPlaceholders: ChannelVeilPlaceholdersView { placeholders }
    /// Whether VoiceOver can reach the placeholders. Tests.
    var debugPlaceholdersAreHidden: Bool { placeholders.accessibilityElementsHidden }
    #endif
}
