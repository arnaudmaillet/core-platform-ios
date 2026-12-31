import DesignSystem
import EmoteKit
import UIKit

/// The title field: a row of the form, its words semibold over the caption's.
///
/// ⚠️ **DRAWN, TYPED INTO, AND NOT SENT** (`dev/BACKEND_GAPS.md` §21).
/// `post.v1` has exactly one free-text field, `caption`, and folding a title
/// into it would publish a composite string no reader could split back apart.
final class NewPostTitleCell: UICollectionViewListCell {
    let field = FormField(.init(
        name: "Title", isHeading: true, placeholder: "Add a title", keyboard: .init(returnKey: .next), ground: .row
    ))

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.pin(to: contentView, insets: Self.fieldInsets)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The rows under it start their words here, and so does the line between
    /// two rows.
    private static let side = Spacing.lg + Spacing.xs
    /// The edit sheet's cover row, on the words' line.
    static let textInsets = NSDirectionalEdgeInsets(
        top: Spacing.md, leading: side, bottom: Spacing.md, trailing: side
    )
    /// The same sides; a field has its own room over and under its words.
    static let fieldInsets = NSDirectionalEdgeInsets(top: 0, leading: side, bottom: 0, trailing: side)

    /// `caption`: where Next goes.
    func configure(
        text: String, onChange: @escaping (String) -> Void, caption: @escaping () -> NewPostCaptionCell?
    ) {
        field.onChange = onChange
        field.onReturn = { caption()?.field.focus() }
        if field.text != text { field.text = text }
    }
}

/// The caption field: the form's several lines with emotes in them (#699),
/// growing to ten, then scrolling, so a long caption never pushes the settings
/// off the screen. Its words are the caption as it is sent, mention links
/// included (#3134).
final class NewPostCaptionCell: UICollectionViewListCell {
    let field = FormField.emotes(.init(
        kind: .lines(minimum: 4, maximum: 10), name: "Caption", placeholder: "Write a caption\u{2026}", ground: .row
    ))

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.pin(to: contentView, insets: NewPostTitleCell.fieldInsets)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(text: String, onChange: @escaping (String) -> Void) {
        field.onChange = onChange
        field.text = text
    }
}
