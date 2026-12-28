import UIKit

/// A form's input, found by what VoiceOver calls it and typed in as a finger
/// would, whatever the screen builds it with (#3185).
@MainActor
public struct TypedInput {
    public let view: UIView

    public init?(_ name: String, in page: UIView) {
        guard let found = Self.inputs(in: page).first(where: { $0.accessibilityLabel == name }) else { return nil }
        view = found
    }

    /// The first text field or text view of a page.
    public init?(firstIn page: UIView) {
        guard let found = Self.inputs(in: page).first else { return nil }
        view = found
    }

    /// Every text field and text view of a page, from its top.
    public static func all(in page: UIView) -> [TypedInput] { inputs(in: page).map { TypedInput($0) } }

    private init(_ view: UIView) { self.view = view }

    private static func inputs(in view: UIView) -> [UIView] {
        if view is UITextField || view is UITextView { return [view] }
        return view.subviews.flatMap(inputs)
    }

    public var field: UITextField? { view as? UITextField }
    public var textView: UITextView? { view as? UITextView }
    public var text: String { field?.text ?? textView?.text ?? "" }

    public var isShown: Bool {
        var here: UIView? = view
        while let step = here {
            if step.isHidden { return false }
            here = step.superview
        }
        return true
    }

    /// Whether a finger can reach it: neither it nor what holds it is locked.
    public var isTouchable: Bool {
        var here: UIView? = view
        while let step = here {
            if !step.isUserInteractionEnabled { return false }
            here = step.superview
        }
        return true
    }

    /// Replaces every word with `words`, or types `words` after them.
    public func type(_ words: String, after: Bool = false) {
        let end = (text as NSString).length
        let range = after ? NSRange(location: end, length: 0) : NSRange(location: 0, length: end)
        let typed = (text as NSString).replacingCharacters(in: range, with: words)
        if let field {
            guard field.delegate?.textField?(field, shouldChangeCharactersIn: range, replacementString: words) ?? true
            else { return }
            field.text = typed
            send(.editingChanged, from: field)
        } else if let textView {
            guard textView.delegate?.textView?(textView, shouldChangeTextIn: range, replacementText: words) ?? true
            else { return }
            textView.text = typed
            textView.delegate?.textViewDidChange?(textView)
        }
    }

    /// The return key.
    public func pressReturn() {
        guard let field else { return }
        send(.editingDidEndOnExit, from: field)
    }

    /// ⚠️ NOT `sendActions(for:)`: a package's tests run with no
    /// `UIApplication`, and there it calls a control's `UIAction`s only, never
    /// a target and its selector.
    private func send(_ event: UIControl.Event, from control: UIControl) {
        control.enumerateEventHandlers { action, targetAction, events, _ in
            guard events.contains(event) else { return }
            if let action {
                control.sendAction(action)
            } else if let (target, selector) = targetAction {
                _ = (target as? NSObject)?.perform(selector, with: control)
            }
        }
    }
}
