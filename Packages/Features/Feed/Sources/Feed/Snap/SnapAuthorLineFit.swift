import CoreGraphics
import DesignSystem
import ThreadKit

/// WHO GIVES WAY ON THE AUTHOR LINE NOW THE ACTIONS STAND ON IT (#3044, the
/// owner 2026-12-19, the default since #3060):
///
/// ```
///   [face][name / context line …][Follow][♥ ☆ ↗]
/// ```
///
/// 1. the four actions keep their whole width — the right half of the line
///    (`SnapAuthorLineView.Metrics.actionsShare`, the owner 2026-12-20),
///    never truncated, never folded;
/// 2. Follow comes next;
/// 3. the name and its context line take what is left, truncating at their
///    end.
///
/// FOLLOW FOLDS INTO ITS GLYPH when the word would leave the name
/// under its floor (`nameFloor`, about 8 characters): the person-plus glyph
/// (`AuthorFollowBareButton.setFolded`), as wide as the face. A name shorter than the floor
/// that fits beside the word keeps the word. With no Follow (already
/// followed, the viewer's own post) the name takes its room.
///
/// Pure arithmetic on measured widths, decided per layout pass by the line
/// (`SnapAuthorLineView`), pinned by `SnapAuthorLineFitTests` at 375, 393
/// and 440 pt.
enum SnapAuthorLineFit {
    /// The face Follow wears.
    enum Follow: Equatable {
        /// No Follow on the line.
        case none
        /// The word, "Follow".
        case word
        /// The person-plus glyph alone (bare since #3143).
        case round
    }

    /// The least the name is given before Follow folds: about 8 characters
    /// at the name's size (body semibold at the default size), the owner's
    /// figure (2026-12-19). `SnapAuthorLineFitTests` measures eight letters
    /// and an ellipsis at the name's font against it; the device check
    /// confirms it.
    static let nameFloor: CGFloat = 88

    /// What the line holds, measured.
    struct Input: Equatable {
        /// The line's width: from the caption's leading edge to the sound
        /// column's outer edge.
        var width: CGFloat
        /// The face and the gap after it.
        var face: CGFloat
        var faceGap: CGFloat
        /// The name's (or its context line's, the wider) natural width.
        var name: CGFloat
        /// Follow's word width; nil when there is no Follow to show.
        var followWord: CGFloat?
        /// The round button's width.
        var followRound: CGFloat
        /// Name → Follow.
        var followGap: CGFloat
        /// The four actions, whole, and the gap before them.
        var actions: CGFloat
        var actionsGap: CGFloat
        var nameFloor: CGFloat = SnapAuthorLineFit.nameFloor
    }

    /// Follow's face and the room the name gets.
    struct Result: Equatable {
        var follow: Follow
        var nameWidth: CGFloat
        /// Whether the name is cut.
        var truncatesName: Bool
    }

    /// The line's width on a `screenWidth` phone in portrait: from the
    /// caption's leading edge (`Spacing.lg` in) to the sound column's outer
    /// edge (`SnapActionColumn.trailingInset` in).
    static func lineWidth(screenWidth: CGFloat) -> CGFloat {
        screenWidth - Spacing.lg - SnapActionColumn.trailingInset
    }

    /// How much of that line the actions take (2026-12-21): from the
    /// screen's middle, where their group starts (the screen's right half),
    /// to the line's end.
    static func actionsSpan(screenWidth: CGFloat) -> CGFloat {
        screenWidth * SnapAuthorLineView.Metrics.actionsShare - SnapActionColumn.trailingInset
    }

    static func resolve(_ input: Input) -> Result {
        // 1. The actions first, whole.
        let room = input.width - input.face - input.faceGap - input.actionsGap - input.actions
        guard let word = input.followWord else { return result(.none, name: input.name, room: room) }
        // 2. Follow's word, unless it leaves the name under its floor.
        let besideWord = room - input.followGap - word
        if besideWord >= min(input.name, input.nameFloor) {
            return result(.word, name: input.name, room: besideWord)
        }
        // 3. Folded, the name takes what the round button leaves.
        return result(.round, name: input.name, room: room - input.followGap - input.followRound)
    }

    private static func result(_ follow: Follow, name: CGFloat, room: CGFloat) -> Result {
        let width = max(0, min(name, room))
        return Result(follow: follow, nameWidth: width, truncatesName: name > room)
    }
}
