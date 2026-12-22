import UIKit

/// The new post's caption field, on the edit sheet (#3109).
extension NewPostCaptionCell {
    /// What the field says: the emoji and `:code:`s that are sent.
    var text: String { field.plainText }

    /// The keys up, the caret after the last word.
    func beginEditing() {
        field.becomeFirstResponder()
        field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
    }
}
