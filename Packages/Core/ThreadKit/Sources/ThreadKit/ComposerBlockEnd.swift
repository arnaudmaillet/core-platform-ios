import DesignSystem
import UIKit

/// THE BLOCK'S LAST BUTTON (#3160): the microphone, then the send in its disc.
///
/// ⚠️ THE FIELD'S OWN CONTENT, NEVER A GLASS NOR A BAR'S ITEM (the owner on the
/// device, 2026-12-26: « il faudrait qu'ils fassent partie du container
/// liquidglass de l'input »): laid over the block, the row's item
/// (`TrailingBubbleBar`) stayed still while the glass stretched under a finger,
/// and drew its own bubble when touched. One face changes into the next as a
/// bar's item does, in this glass (`ContentMorphBar`).
final class ComposerBlockEnd: UIView {
    typealias Worn = TrailingBubbleBar.Worn

    var onTap: (() -> Void)?
    /// Nil: nothing is drawn (a hold's disc is in its place, or the row is out
    /// of the block). It still hears the hold under way.
    private(set) var worn: Worn?

    private let disc = UIView()
    private let button = UIButton(configuration: .plain())
    private let morph = ContentMorphBar()

    static let discSide: CGFloat = 32
    static let microphone = glyph(.mic, role: .control, CommentsInputBar.toolGlyphPointSize, CommentsInputBar.toolTint)
    static let arrow = glyph(.sendArrow, role: .primary, 15, .white)

    /// COLOUR BAKED IN, as the field's other glyphs.
    private static func glyph(_ symbol: AppSymbol, role: SymbolRole, _ size: CGFloat, _ ink: UIColor) -> UIImage? {
        symbol.image(role: role, .init(pointSize: size, weight: .medium, scale: .large))?
            .withTintColor(ink, renderingMode: .alwaysOriginal)
    }

    init() {
        super.init(frame: .zero)
        disc.layer.cornerRadius = Self.discSide / 2
        disc.isUserInteractionEnabled = false
        disc.constrain(in: self) { parent in
            disc.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            disc.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
            disc.widthAnchor.constraint(equalToConstant: Self.discSide)
            disc.heightAnchor.constraint(equalToConstant: Self.discSide)
        }
        button.configuration?.contentInsets = .zero
        button.configuration?.baseForegroundColor = .white
        button.maximumContentSizeCategory = .large
        button.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
        button.pin(to: self)
        draw()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func wear(_ worn: Worn?, animated: Bool) {
        guard worn != self.worn else { return }
        let before = self.worn
        self.worn = worn
        guard animated, before != nil, worn != nil, before?.face != worn?.face else {
            morph.finish()
            return UIView.performWithoutAnimation {
                draw()
                layoutIfNeeded()
            }
        }
        morph.play(in: self) { draw() }
    }

    private func draw() {
        let face = worn?.face
        // Never hidden: the finger that holds the microphone is on it.
        disc.alpha = switch face {
        case nil, .microphone: 0
        case .emptySend: 0.35
        case .send, .sending: 1
        }
        disc.backgroundColor = CommentsInputBar.sendTint
        button.alpha = face == nil ? 0 : 1
        button.configuration?.showsActivityIndicator = face == .sending
        button.configuration?.image = switch face {
        case nil, .sending: nil
        case .microphone: Self.microphone
        case .send, .emptySend: Self.arrow
        }
        button.isEnabled = worn?.isEnabled ?? false
        button.accessibilityLabel = worn?.label
        button.accessibilityElementsHidden = worn == nil
        button.showsLargeContentViewer = true
        button.largeContentTitle = worn?.label
    }

    #if DEBUG
    var debugDiscShows: Bool { disc.alpha > 0 }
    #endif
}
