import DesignSystem
import CoreModels
import MediaCore
import MediaCoreFixtures
import MediaUI
import UIKit
import Testing
@testable import PostGrid

/// The row's closing line — comments, likes, repost, save — and the band above
/// it, which names the person and says when, and carries nothing a finger
/// presses but the "...".
@MainActor
struct RowActionsTests {
    private static func post(name: String = "Sofía", handle: String = "sofia") -> GalleryPost {
        GalleryPost(
            id: PostID("p"), kind: .text, isRepost: false,
            thumbnailURL: nil, caption: "A note.", publishedAtMS: 0,
            authorID: ProfileID("a"), authorName: name, authorHandle: handle,
            reactionCount: 160, commentCount: 12
        )
    }

    private func row(
        name: String = "Sofía", handle: String = "sofia", width: CGFloat = 343,
        wired: Bool = true
    ) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        cell.configure(
            with: Self.post(name: name, handle: handle),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        if wired {
            cell.onRepostTapped = {}
            cell.onBookmarkTapped = {}
            cell.authorMenuActions = { [.report(perform: {})] }
        }
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = cell.frame
        cell.bounds.size.height = cell.preferredLayoutAttributesFitting(attributes).frame.height
        cell.layoutIfNeeded()
        return cell
    }

    private func buttons(in view: UIView) -> [UIButton] {
        func walk(_ view: UIView) -> [UIButton] {
            // The controls: the band's "..." and the line's save and repost
            // (the post's comments and likes are its other two buttons).
            if let button = view as? AppIconButton {
                return button.content.count == nil || button.accessibilityLabel == "Save" ? [button] : []
            }
            if let button = view as? UIButton { return [button] }
            return view.subviews.flatMap(walk)
        }
        return walk(view).filter { !$0.isHidden && $0.superviewChainIsVisible }
    }

    /// The line's chips: the indicator's capsule and the card's actions.
    private func pills(in view: UIView) -> [UIView] {
        func walk(_ view: UIView) -> [UIView] {
            if view is PostMetaPillView || view is AppIconButton { return [view] }
            return view.subviews.flatMap(walk)
        }
        return walk(view).filter { !$0.isHidden && $0.superviewChainIsVisible }
    }

    private func labels(in view: UIView) -> [UILabel] {
        if let label = view as? UILabel { return [label] }
        return view.subviews.flatMap(labels(in:))
    }

    private func band(in cell: PostGridListRowCell) -> PostAuthorBandView? {
        func walk(_ view: UIView) -> PostAuthorBandView? {
            if let band = view as? PostAuthorBandView { return band }
            for child in view.subviews { if let found = walk(child) { return found } }
            return nil
        }
        return walk(cell.contentView)
    }

    /// ⚠️ THE REQUIREMENT: one line of controls, at the foot of the card, and
    /// the band above carries only the "...".
    ///
    /// Two clusters of controls per card — repost and save beside the name,
    /// the counts under the caption — was the defect. Every button but the
    /// overflow now sits BELOW the caption, and the overflow is alone above it.
    @Test func everyControlButTheOverflowIsInTheClosingLine() throws {
        let cell = row()
        let captionLabel = try #require(labels(in: cell.contentView).first {
            $0.font == .appFont(forTextStyle: .body)
        })
        let caption = captionLabel.convert(captionLabel.bounds, to: cell.contentView)
        let controls = buttons(in: cell.contentView)
        #expect(controls.count == 3)

        let above = controls.filter { $0.convert($0.bounds, to: cell.contentView).maxY <= caption.minY }
        let below = controls.filter { $0.convert($0.bounds, to: cell.contentView).minY >= caption.maxY }
        #expect(above.count == 1)
        #expect(above.first?.accessibilityLabel == "More actions")
        #expect(Set(below.map(\.accessibilityLabel)) == ["Repost", "Save"])
    }

    /// The closing line reads `[save] [repost] [comments] [likes]`: what
    /// the viewer does leads, at the line's inset (`actionLineInset`), and what the post has
    /// closes the line at the same inset on the other side.
    @Test func theClosingLineReadsControlsThenCounts() throws {
        let cell = row()
        let ordered = pills(in: cell.contentView).sorted {
            $0.convert($0.bounds, to: cell.contentView).minX < $1.convert($1.bounds, to: cell.contentView).minX
        }
        #expect(ordered.count == 4)
        // The controls lead, the counters close (all the app's button, #934).
        let line = ordered.compactMap { $0 as? AppIconButton }
        #expect(line.count == 4)
        #expect(line[0].content.count != nil && line[1].content.count == nil)
        #expect(line[2].content.count != nil && line[3].content.count != nil)
        let controls = buttons(in: cell.contentView).filter { $0.accessibilityLabel != "More actions" }
            .sorted { $0.convert($0.bounds, to: cell.contentView).minX < $1.convert($1.bounds, to: cell.contentView).minX }
        #expect(controls.map(\.accessibilityLabel) == ["Save", "Repost"])
        // The boxes HANG past the column by the air they leave before their
        // ink (plain actions, 2026-09-30), so the ink is what sits on it —
        // measured on the ink in `PlainCardActionsTests`.
        let first = try #require(ordered.first as? AppIconButton)
        let last = try #require(ordered.last as? AppIconButton)
        let leading = first.convert(first.bounds, to: cell.contentView).minX
        let trailing = cell.contentView.bounds.maxX
            - last.convert(last.bounds, to: cell.contentView).maxX
        #expect(abs(leading + PostCardAction.inkLeading(first) - PostGridListRowCell.actionLineInset) < 0.5,
                "box at \(leading), hang \(cell.closingLineHang)")
        #expect(abs(trailing + PostCardAction.inkTrailing(last) - PostGridListRowCell.actionLineInset) < 0.5)
        // One step between two of them, all along the line (#3253).
        let edges = ordered.map { $0.convert($0.bounds, to: cell.contentView).minX }
        let steps = zip(edges.dropFirst(), edges).map { $0 - $1 }
        for step in steps { #expect(abs(step - steps[0]) < 1, "a step of \(step)") }
    }

    /// ⚠️ Every capsule on the line is the SAME height, measured against a
    /// real counter chip rather than the constant — two pills that agree on a
    /// number and disagree on screen is the failure the shared height exists
    /// to make impossible.
    @Test func theControlsWearTheSamePillAsTheCounters() throws {
        let cell = row()
        let heights = pills(in: cell.contentView).map(\.bounds.height)
        let first = try #require(heights.first)
        #expect(first > 0)
        for height in heights { #expect(abs(height - first) < 0.5) }
        #expect(abs(first - PostMetaPillView.height) < 0.5)
    }

    /// A control with no handler is not drawn. The same rule the "..." follows:
    /// visibility tracks the ANSWER, never the presence of a provider.
    @Test func aControlWithNoHandlerIsNotDrawn() {
        let bare = row(wired: false)
        #expect(buttons(in: bare.contentView).isEmpty)

        bare.onBookmarkTapped = {}
        #expect(buttons(in: bare.contentView).map(\.accessibilityLabel) == ["Save"])
    }

    /// ⚠️ THE NAME GIVES WAY TO THE "...", never the other way round.
    ///
    /// A name and a handle are the compressible half of the band — they
    /// already truncate by tail — and a long one must give way rather than
    /// push the control off the card.
    @Test func aLongNameGivesWayToTheOverflow() throws {
        let squeezed = row(
            name: "Bartholomew Fitzgerald-Montgomery the Third",
            handle: "bartholomew.fitzgerald.montgomery.the.third",
            width: 300
        )
        let roomy = row(width: 300)
        let squeezedMenu = try #require(buttons(in: squeezed.contentView).first { $0.accessibilityLabel == "More actions" })
        let roomyMenu = try #require(buttons(in: roomy.contentView).first { $0.accessibilityLabel == "More actions" })
        #expect(abs(squeezedMenu.bounds.width - roomyMenu.bounds.width) < 0.5)
        #expect(squeezedMenu.convert(squeezedMenu.bounds, to: squeezed.contentView).maxX
            <= squeezed.contentView.bounds.width + 0.5)

        func labels(_ view: UIView) -> [UILabel] {
            if let label = view as? UILabel { return [label] }
            return view.subviews.flatMap(labels)
        }
        let nameLabel = try #require(labels(squeezed.contentView).first { $0.text?.hasPrefix("Bartholomew") == true })
        #expect(nameLabel.bounds.width < nameLabel.intrinsicContentSize.width)
    }

    /// The date lives on the line under the name — "@handle · now", its age
    /// in a label of its own so it is never cut (#3036) — and nowhere else
    /// on the card: the closing line is controls only.
    @Test func theDateSitsOnTheHandlesLine() throws {
        let cell = row()
        let age = TimeText.string(Date(timeIntervalSince1970: 0), as: .age)
        func labels(_ view: UIView) -> [UILabel] {
            if let label = view as? UILabel { return [label] }
            return view.subviews.flatMap(labels)
        }
        let visible = labels(cell.contentView).filter { !$0.isHidden && $0.superviewChainIsVisible }
        let dated = visible.filter { $0.text?.contains(age) == true }
        #expect(dated.count == 1)
        #expect(dated.first?.text == AuthorContextLine.ageSeparator + age)
        #expect(cell.debugAuthorContextLine.text == "@sofia · \(age)")
        #expect(cell.authorBand.model?.age == age)
    }

    /// The name leads the card's type: the caption's size, in bold, so who
    /// said it outranks what they said, and the handle a step below both.
    @Test func theNameIsBoldAtTheCaptionsSizeAndTheHandleAStepBelow() throws {
        let cell = row()
        func labels(_ view: UIView) -> [UILabel] {
            if let label = view as? UILabel { return [label] }
            return view.subviews.flatMap(labels)
        }
        let name = try #require(labels(cell.contentView).first { $0.text == "Sofía" })
        let handle = try #require(labels(cell.contentView).first { $0.text?.hasPrefix("@sofia") == true })
        #expect(name.font.pointSize == UIFont.appFont(forTextStyle: .body).pointSize)
        #expect(name.font.fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(handle.font.pointSize < name.font.pointSize)
    }

    /// The save control reports the store's answer and never its own: it is set
    /// from outside, before and after a toggle, so a store that refused would
    /// leave the glyph telling the truth.
    @Test func theSaveGlyphFollowsTheStateItIsGiven() {
        let cell = row()
        cell.isBookmarked = true
        #expect(cell.visibleRowActions.saved)
        cell.onBookmarkTapped?()
        #expect(cell.visibleRowActions.saved)
        cell.isBookmarked = false
        #expect(!cell.visibleRowActions.saved)
    }

    /// A stand-in card must match the ROW, not the design: a surface that wired
    /// neither control shows neither, and a stand-in drawing all three would end
    /// every dismissal with two controls vanishing.
    @Test func aStandInIsToldWhatTheRowActuallyDraws() {
        let wired = row()
        let standIn = row(wired: false)
        let shown = wired.visibleRowActions

        standIn.showRowActionsAsScenery(
            repost: shown.repost, bookmark: shown.bookmark, share: shown.share, saved: shown.saved
        )

        #expect(standIn.visibleRowActions == shown)
    }

    /// ⚠️ A BARE band — a profile's own rows — names nobody and keeps only
    /// the "...", on a line a pill tall rather than a disc tall; the date
    /// moves to the closing line, leading it.
    @Test func aBareBandKeepsTheOverflowAndTheDateLeadsTheClosingLine() throws {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 343, height: 200))
        cell.configure(
            with: Self.post(), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            showsAuthorIdentity: false
        )
        cell.authorMenuActions = { [.report(perform: {})] }
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = cell.frame
        cell.bounds.size.height = cell.preferredLayoutAttributesFitting(attributes).frame.height
        cell.layoutIfNeeded()

        // Named apart from the helper: an older compiler resolves `band` inside
        // the macro to the constant being declared and refuses the call.
        let bandView = try #require(band(in: cell))
        #expect(abs(bandView.bounds.height - PostAuthorBandView.bareHeight) < 0.5)
        #expect(cell.authorBand.captionOffset == PostAuthorBandView.captionOffset(showsIdentity: false))
        #expect(cell.authorBandModel?.showsIdentity == false)

        func labels(_ view: UIView) -> [UILabel] {
            if let label = view as? UILabel { return [label] }
            return view.subviews.flatMap(labels)
        }
        let visible = labels(bandView).filter { !$0.isHidden && $0.superviewChainIsVisible }
        #expect(visible.isEmpty)
        #expect(buttons(in: bandView).map(\.accessibilityLabel) == ["More actions"])

        // The date, on the closing line, at the line's inset — before the
        // counters.
        let age = TimeText.string(Date(timeIntervalSince1970: 0), as: .age)
        let date = try #require(labels(cell.contentView).first {
            $0.text == age && !$0.isHidden && $0.superviewChainIsVisible
        })
        let dateFrame = date.convert(date.bounds, to: cell.contentView)
        #expect(abs(dateFrame.minX - PostGridListRowCell.actionLineInset) < 0.5)
        let counters = pills(in: cell.contentView)
        #expect(counters.count == 2)
        for pill in counters {
            let frame = pill.convert(pill.bounds, to: cell.contentView)
            #expect(frame.minX > dateFrame.maxX)
            #expect(abs(frame.midY - dateFrame.midY) < 1)
        }
    }

    /// And a bare band with NOTHING to offer — the viewer's own post — is no
    /// band: the caption starts at the card's top, and no "..." is drawn.
    @Test func aBareBandWithNoMenuCollapses() throws {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 343, height: 200))
        cell.configure(
            with: Self.post(), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            showsAuthorIdentity: false
        )
        cell.authorMenuActions = { [] }
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = cell.frame
        cell.bounds.size.height = cell.preferredLayoutAttributesFitting(attributes).frame.height
        cell.layoutIfNeeded()

        #expect(cell.authorBand.captionOffset == 0)
        #expect(cell.authorBandModel == nil)
        #expect(buttons(in: cell.contentView).isEmpty)
        let caption = try #require(labels(in: cell.contentView).first {
            $0.font == .appFont(forTextStyle: .body)
        })
        #expect(abs(caption.convert(caption.bounds, to: cell.contentView).minY
            - PostGridListRowCell.captionTopInset) < 0.5)
        // The row still says when.
        #expect(cell.authorBand.model?.age == TimeText.string(Date(timeIntervalSince1970: 0), as: .age))
    }

    /// And a post that carries no author at all is bare whatever the caller
    /// asks — there is nobody to draw.
    @Test func anUnauthoredPostIsBare() {
        let post = GalleryPost(
            id: PostID("p"), kind: .text, isRepost: false, thumbnailURL: nil,
            caption: "A note.", publishedAtMS: 0
        )
        #expect(PostAuthorBandView.Model(post: post).showsIdentity == false)
        #expect(PostAuthorBandView.Model(post: post, showsIdentity: true).showsIdentity == false)
        #expect(PostAuthorBandView.Model(post: Self.post(), showsIdentity: false).showsIdentity == false)
        #expect(PostAuthorBandView.Model(post: Self.post()).showsIdentity)
    }

    /// The stand-in's date is the ROW's reading, carried on the model.
    @Test func anOverriddenAgeTravelsOnTheModel() {
        let cell = row()
        cell.overrideAgeText("7m")
        #expect(cell.authorBand.model?.age == "7m")
        #expect(cell.authorBandModel?.age == "7m")
        #expect(cell.authorBandModel?.handle == "sofia")
    }
}
