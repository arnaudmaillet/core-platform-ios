import UIKit

/// A field at rest that another view stands in for while it is written in
/// (#3170): the bar's "Add a comment…" (`BarItems.field`), which a composer
/// takes up to the keys and brings back. ONE capsule on screen: while lent,
/// this one draws neither its capsule nor its words, and keeps its place.
@MainActor
public protocol LentField: AnyObject {
    /// Its capsule as drawn, in its window's space; nil off screen.
    var capsuleInWindow: CGRect? { get }
    /// Its capsule where it stands AT REST, whatever a finger or a transition
    /// does to it now: where a view that stood in for it brings it back.
    var capsuleAtRest: CGRect? { get }
    /// The words at rest, with where they start in the capsule; nil for none.
    var restingWords: LentFieldWords? { get }
    /// Another view stands in its place: its capsule and its words are not
    /// drawn, its room in the bar stays.
    var isLent: Bool { get set }
    /// What stands after it in the bar, whose place a voice take borrows too:
    /// the mic, then the take's own controls. Nil for nothing.
    var neighbour: (any LentField)? { get }
}

extension LentField {
    public var neighbour: (any LentField)? { nil }
    public var capsuleAtRest: CGRect? { capsuleInWindow }
}

/// The words of a field at rest, for the view that stands in for it.
public struct LentFieldWords: Equatable {
    public var text: String
    public var font: UIFont
    public var ink: UIColor
    /// From the capsule's leading edge to the words.
    public var leading: CGFloat
    /// The scale `font` is drawn at. ⚠️ Not a smaller font in its place: a
    /// font's letters stand closer the larger it is, and 19 pt drawn at 5/6
    /// is 2 % narrower than 16 pt (the owner's recording, 2027-01-01).
    public var scale: CGFloat

    public init(text: String, font: UIFont, ink: UIColor, leading: CGFloat, scale: CGFloat = 1) {
        self.text = text
        self.font = font
        self.ink = ink
        self.leading = leading
        self.scale = scale
    }
}
