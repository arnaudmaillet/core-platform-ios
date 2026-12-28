import UIKit

/// A form's input, found by what VoiceOver calls it and typed in as a finger
/// would, whatever the screen builds it with (#3185).
@MainActor
struct TypedInput {
    let view: UIView

    init?(_ name: String, in page: UIView) {
        guard let found = Self.inputs(in: page).first(where: { $0.accessibilityLabel == name }) else { return nil }
        view = found
    }

    /// The first text field or text view of a page.
    init?(firstIn page: UIView) {
        guard let found = Self.inputs(in: page).first else { return nil }
        view = found
    }

    private static func inputs(in view: UIView) -> [UIView] {
        if view is UITextField || view is UITextView { return [view] }
        return view.subviews.flatMap(inputs)
    }

    var field: UITextField? { view as? UITextField }
    var textView: UITextView? { view as? UITextView }
    var text: String { field?.text ?? textView?.text ?? "" }

    var isShown: Bool {
        var here: UIView? = view
        while let step = here {
            if step.isHidden { return false }
            here = step.superview
        }
        return true
    }

    /// Replaces every word with `words`, or types `words` after them.
    func type(_ words: String, after: Bool = false) {
        let end = (text as NSString).length
        let range = after ? NSRange(location: end, length: 0) : NSRange(location: 0, length: end)
        let typed = (text as NSString).replacingCharacters(in: range, with: words)
        if let field {
            guard field.delegate?.textField?(field, shouldChangeCharactersIn: range, replacementString: words) ?? true
            else { return }
            field.text = typed
            field.sendActions(for: .editingChanged)
        } else if let textView {
            guard textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: words) ?? true
            else { return }
            textView.text = typed
            textView.delegate?.textViewDidChange?(textView)
        }
    }

    /// The return key.
    func pressReturn() { field?.sendActions(for: .editingDidEndOnExit) }
}
