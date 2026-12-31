import DesignSystem
import UIKit

/// A row of the sign-in forms that asks for words: the app's `FormField`
/// (#3185) on the row itself, as wide as the row's margins. Of several fields
/// (the app's code, or a backup code) one shows at a time.
final class FormFieldCell: UITableViewCell {
    init(_ fields: FormField...) {
        super.init(style: .default, reuseIdentifier: nil)
        selectionStyle = .none
        for field in fields.dropFirst() { field.isHidden = true }
        let stack = UIStackView(arrangedSubviews: fields)
        stack.axis = .vertical
        stack.constrain(in: contentView) { parent in
            stack.leadingAnchor.constraint(equalTo: parent.layoutMarginsGuide.leadingAnchor)
            stack.trailingAnchor.constraint(equalTo: parent.layoutMarginsGuide.trailingAnchor)
            stack.topAnchor.constraint(equalTo: parent.topAnchor)
            stack.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
