import CoreModels
import DesignSystem
import FeedInterface
import MediaCore
import PostGrid
import UIKit

/// A showcase's attachment on the Text Post screen (#2216): the channel's
/// FULL card, as the post will show it, with a ✕ that removes it — the words
/// then publish as a plain text post.
///
/// ```
///   ╭───────────────────────────────╮
///   │ (◉) Daily light 📣        (✕) │
///   │     820 subscribers           │
///   │     Tonight's light…          │
///   │ [            Open           ] │
///   ╰───────────────────────────────╯
/// ```
///
/// - **The card is a preview here:** it takes no touch — its Open would
///   leave the sheet for the channel the author is sharing — so only the ✕
///   answers.
/// - **Its place on the map** is the page's own row, under it (#3102).
final class ShowcaseAttachmentView: UIView {
    /// The ✕: the author takes the card off.
    var onRemove: (() -> Void)?

    let card = PostEmbedView()
    private let removeButton = AppIconButton(style: .bubble(.material), content: .symbol(AppSymbol.closeMark.rawValue))

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func build() {
        removeButton.accessibilityLabel = ShowcaseCopy.removeCard
        removeButton.addAction(UIAction { [weak self] _ in self?.onRemove?() }, for: .primaryActionTriggered)
        // The card is the post's, drawn as its page will draw it.
        let cardHolder = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        removeButton.translatesAutoresizingMaskIntoConstraints = false
        cardHolder.addSubview(card)
        cardHolder.addSubview(removeButton)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: cardHolder.topAnchor),
            card.leadingAnchor.constraint(equalTo: cardHolder.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: cardHolder.trailingAnchor),
            card.bottomAnchor.constraint(equalTo: cardHolder.bottomAnchor),
            // The ✕ sits on the card's corner, as a removable attachment's.
            removeButton.topAnchor.constraint(equalTo: cardHolder.topAnchor, constant: Spacing.xs),
            removeButton.trailingAnchor.constraint(equalTo: cardHolder.trailingAnchor, constant: -Spacing.xs),
        ])

        cardHolder.pin(to: self)
    }

    /// Shows `embed`'s card, full size.
    func show(_ embed: PostEmbed, pipeline: ImagePipeline?) {
        card.show(embed, size: .full, pipeline: pipeline)
        // A preview: the card's own action would leave the sheet.
        card.isUserInteractionEnabled = false
    }

    #if DEBUG
    func debugRemove() { onRemove?() }
    #endif
}

/// The showcase composer's words (#2216), in one place.
enum ShowcaseCopy {
    static let removeCard = "Remove channel card"
}
