import DesignSystem
import Testing
import UIKit
@testable import Feed

/// A COMMENT OVER A MEDIA (#3151): the danmaku, the stream and "No comments
/// yet" are one view, and a small table is all that sets them apart.
@MainActor
struct MediaCommentViewTests {
    private static func view(_ role: MediaCommentRole, _ text: String, size: CGSize) -> MediaCommentView {
        let view = MediaCommentView(role: role)
        view.frame = CGRect(origin: .zero, size: size)
        view.configure(
            text: text, face: .person(monogram: "AM", url: nil), pipeline: nil,
            outline: OutlinedText.outline(increasedContrast: false)
        )
        view.layoutIfNeeded()
        return view
    }

    /// The danmaku's numbers, unchanged by the lift: a 20 pt face 1 pt in,
    /// the text 6 pt past it on one line of 12 pt semibold, 8 pt after it.
    /// The stream: a 28 pt face on the leading edge, two lines of 13 pt
    /// semibold.
    @Test func theTwoRolesAreTheTable() {
        let danmaku = MediaCommentRole.danmaku, stream = MediaCommentRole.stream
        #expect(danmaku.faceSide == 20 && danmaku.faceInset == 1 && danmaku.faceGap == 6 && danmaku.trailingRoom == 8)
        #expect(danmaku.lines == 1 && danmaku.font == UIFont.scaledFont(forTextStyle: .caption1, weight: .semibold))
        #expect(stream.faceSide == 28 && stream.faceInset == 0 && stream.lines == 2)
        #expect(stream.font == UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold))
        let width: CGFloat = 135 // 1 + 20 + 6 + the text + 8
        #expect(danmaku.width(forText: 100) == width)
    }

    /// Both draw the same way: white letters, the app's one outline, no fill,
    /// no blur, no mask and no layer shadow on anything that moves.
    @Test func bothRolesWearTheSameLookAndNoGround() {
        for role in [MediaCommentRole.danmaku, .stream] {
            let view = Self.view(role, "so good", size: CGSize(width: 240, height: 44))
            #expect(view.debugLabel.textColor == .white)
            #expect(view.debugLabel.outline == OutlinedText.outline(increasedContrast: false))
            #expect(view.subviews.count == 2, "a third part: \(view.subviews)")
            for part in [view, view.debugLabel] as [UIView] {
                #expect((part.backgroundColor?.cgColor.alpha ?? 0) == 0, "a ground")
                #expect(part.layer.mask == nil && part.layer.shadowOpacity == 0)
            }
            #expect(view.avatarView.frame.width == role.faceSide && abs(view.avatarView.frame.midY - 22) < 0.5)
        }
    }

    /// The picture is drawn once: the outline it already has asks for no new
    /// one, so a bubble that flies or a row that fades carries it as it is.
    @Test func theSameOutlineAsksForNoNewPicture() {
        let label = Self.view(.danmaku, "GG", size: CGSize(width: 120, height: 22)).debugLabel
        label.layer.displayIfNeeded()
        #expect(!label.layer.needsDisplay(), "the premise: the text is drawn")
        label.outline = OutlinedText.outline(increasedContrast: false)
        #expect(!label.layer.needsDisplay(), "the outline it has drew the text again")
        label.outline = OutlinedText.outline(increasedContrast: true)
        #expect(label.layer.needsDisplay(), "Increase Contrast kept the old picture")
    }

    /// The glyph stands on the initials' plate, in a face's place and size.
    @Test func aGlyphTakesTheFacesPlace() {
        let view = MediaCommentView(role: .stream)
        view.configure(
            text: "No comments yet", face: .glyph(.comment), pipeline: nil,
            outline: OutlinedText.outline(increasedContrast: false)
        )
        #expect(view.avatarView.picture.image?.size == CGSize(width: 28, height: 28))
        let width = view.fittingWidth
        #expect(width > view.role.textX + 60, "the words are not measured: \(width)")
        view.prepareForReuse()
        #expect(view.avatarView.picture.image == nil && view.debugLabel.text == nil)
    }
}
