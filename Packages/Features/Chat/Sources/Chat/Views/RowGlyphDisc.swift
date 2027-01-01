import DesignSystem
import UIKit

/// A glyph on a grey disc, the size of a row's face: what a row that stands
/// for no one wears in its place (Hidden requests, the inbox's leading entry).
final class RowGlyphDisc: UIView {
    private let glyphView = UIImageView()

    var glyph: UIImage? {
        get { glyphView.image }
        set { glyphView.image = newValue }
    }

    init(glyph: UIImage? = nil, textStyle: UIFont.TextStyle = .body) {
        super.init(frame: .zero)
        backgroundColor = .secondarySystemFill
        layer.cornerRadius = MonogramAvatarView.rowDiameter / 2
        layer.cornerCurve = .circular
        isUserInteractionEnabled = false
        glyphView.image = glyph
        glyphView.tintColor = .secondaryLabel
        glyphView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: textStyle)
        glyphView.constrain(in: self) { parent in
            glyphView.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            glyphView.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: MonogramAvatarView.rowDiameter),
            heightAnchor.constraint(equalToConstant: MonogramAvatarView.rowDiameter)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
