import CoreModels
@testable import PostSurfaces
import Testing
import UIKit
@testable import Feed

/// The media page's actions in the bottom bar (#2779, `-snap-bottom-actions`):
/// `[↗ ☆ 💬 ♥] │ emotes`, folding on notches as the emotes scroll.
@MainActor
struct SnapBottomActionsTests {
    private let pitch = SnapFooterActionGroup.pitch
    private var notches: [CGFloat] { SnapFooterActionGroup.notches }

    // MARK: - The fold

    @Test func theFourStatesAreTheOnlyRestingOnes() {
        #expect(notches == [0, pitch, 2 * pitch, 3 * pitch])
        typealias Group = SnapFooterActionGroup
        // The thumb's order (the owner, 2026-12-07): the most used by the
        // separator, the least used at the screen's edge.
        #expect(Group.shown(atFold: 0) == [.share, .save, .comments, .like])
        #expect(Group.shown(atFold: 1) == [.save, .comments, .like], "the least used leaves first: share")
        #expect(Group.shown(atFold: 2) == [.comments, .like], "then the star")
        #expect(Group.shown(atFold: 3) == [.comments], "then the heart; 💬 always stays")
        #expect(Group.fold(forOffset: 10 * pitch) == 3, "past the fold, the emotes scroll freely")
    }

    /// A release inside the fold settles on the nearest notch, a fling on
    /// the next one its way, and a fast flick aimed past the fold crosses
    /// them all.
    @Test func aReleaseSettlesOnANotchAndAFlickCrossesThemAll() {
        let snap = { (target: CGFloat, velocity: CGFloat) in
            SnapFooterEmoteStrip.snapTarget(target: target, velocity: velocity, notches: notches)
        }
        #expect(snap(0.4 * pitch, 0) == 0)
        #expect(snap(0.6 * pitch, 0) == pitch)
        #expect(snap(1.4 * pitch, 0) == pitch)
        #expect(snap(2.7 * pitch, 0) == 3 * pitch)
        #expect(snap(1.2 * pitch, 1) == 2 * pitch, "a fling goes on to the next notch its way")
        #expect(snap(2.5 * pitch, -1) == 2 * pitch)
        #expect(snap(5 * pitch, 2) == nil, "a fast flick crosses every notch into the emotes")
        #expect(snap(3 * pitch, 0) == nil, "folded: free")
        #expect(snap(0, 0) == nil, "at rest")
        // The field's two states are the same rule with two notches.
        #expect(SnapFooterEmoteStrip.snapTarget(target: 30, velocity: 0, collapse: 100) == 0)
        #expect(SnapFooterEmoteStrip.snapTarget(target: 30, velocity: 1, collapse: 100) == 100)
    }

    /// Scrubbed by the finger: midway between two notches the leaving icon
    /// is half gone, half shrunk. Left of 💬, it shrinks where its slot
    /// stands and the others come over it (the owner, 2026-12-07); right of
    /// 💬, ♥ slides under it.
    @Test func anIconSlidesUnderItsNeighbourAsTheFingerMoves() {
        let group = makeGroup()
        let rest = { SnapFooterActionGroup.restCentre(of: $0, leading: group.leading) }
        let share = group.debugButton(.share)!, star = group.debugButton(.save)!
        let comments = group.debugButton(.comments)!, heart = group.debugButton(.like)!
        group.setFold(forOffset: 0.5 * pitch)
        #expect(abs(share.alpha - 0.5) < 0.01)
        #expect(abs(share.transform.a - (1 - (1 - SnapFooterActionGroup.foldedScale) * 0.5)) < 0.01)
        #expect(abs(share.center.x - rest(.share)) < 0.5, "↗ stays in place")
        #expect(abs(star.center.x - (rest(.share) + rest(.save)) / 2) < 0.5, "☆ halfway over it")
        group.setFold(forOffset: 1.5 * pitch)
        #expect(abs(star.center.x - rest(.share)) < 0.5, "☆ shrinks where its slot stands")
        #expect(abs(comments.center.x - rest(.share) - pitch / 2) < 0.5, "💬 halfway over it")
        group.setFold(forOffset: 2.5 * pitch)
        #expect(heart.center.x > comments.center.x + 0.5 && heart.center.x < rest(.like) - 0.5, "♥ on its way under 💬")
        group.setFold(forOffset: pitch)
        #expect(group.debugVisibleActions == [.save, .comments, .like])
        group.setFold(forOffset: 3 * pitch)
        #expect(group.debugVisibleActions == [.comments])
    }

    /// Reduce Motion: a notch crossfades in place, nothing slides or shrinks.
    @Test func reduceMotionCrossfades() {
        let group = makeGroup()
        group.reducesMotion = { true }
        group.setFold(forOffset: 2.5 * pitch)
        let heart = group.debugButton(.like)!
        #expect(abs(heart.center.x - SnapFooterActionGroup.restCentre(of: .like, leading: group.leading)) < 0.5)
        #expect(heart.transform.isIdentity)
        #expect(abs(heart.alpha - 0.5) < 0.01)
    }

    /// Coming back, the emotes return to their start before the icons
    /// unfold: one offset drives both, the fold only below `foldDistance`.
    @Test func theWayBackReturnsTheEmotesFirst() {
        let distance = SnapFooterActionGroup.foldDistance
        #expect(SnapFooterActionGroup.fold(forOffset: distance + 120) == 3, "emotes coming back, icons still folded")
        #expect(SnapFooterActionGroup.fold(forOffset: distance) == 3)
        #expect(SnapFooterActionGroup.fold(forOffset: distance - pitch / 2) == 2.5, "then the icons unfold")
        // The separator follows the last icon shown, and the emotes' start
        // moves with it: they stay against it through the fold.
        let group = makeGroup()
        let atRest = group.separatorX
        let restInset = group.emotesLeadingInset
        group.setFold(forOffset: pitch)
        #expect(abs(atRest - group.separatorX - pitch - group.separatorShift) < 0.5)
        // The first emote, at the strip's offset, stays `emotesGap` past it.
        #expect(abs(group.emotesLeadingInset - pitch - group.separatorX - SnapFooterActionGroup.emotesGap) < 0.5)
        #expect(group.emotesLeadingInset < restInset)
    }

    /// Folded, 💬 alone stands centred between the screen's edge and the
    /// separator (the owner, on the device, 2026-12-07); at rest, ↗ keeps
    /// its `gap` before it.
    @Test func foldedTheCommentsIconIsCentredBeforeTheSeparator() {
        let group = makeGroup()
        #expect(group.separatorShift == 0)
        group.setFold(forOffset: 3 * pitch)
        let comments = group.debugButton(.comments)!
        let side = SnapFooterActionGroup.iconSide
        let left = comments.center.x - side / 2
        let right = group.separatorX - (comments.center.x + side / 2)
        #expect(abs(left - right) < 0.5, "left \(left), right \(right)")
        #expect(abs(left - group.leading) < 0.5)
    }

    /// The icons breathe wider than the emotes, and a resting emote's count
    /// stays clear of the strip's leading fade, the widest one included
    /// (the owner, on the device, 2026-12-07: "56.3K" half dissolved).
    @Test func theIconsAreSpacedAndNoRestingCountIsFaded() {
        #expect(SnapFooterActionGroup.gap > SnapFooterEmoteStrip.iconGap)
        let group = makeGroup()
        let widest = ("888.8K" as NSString).size(withAttributes: [.font: SnapFooterEmoteStrip.countFont]).width
        let firstCountStart = group.emotesLeadingInset + SnapFooterActionGroup.iconSide / 2 - widest / 2
        let fadeEnd = group.separatorX + SnapFooterActionGroup.separatorWidth + SnapFooterEmoteStrip.fadeLength
        #expect(firstCountStart >= fadeEnd, "count from \(firstCountStart), fade to \(fadeEnd)")
        // The last icon a gap before the separator, the first emote a gap after.
        let lastIcon = SnapFooterActionGroup.restCentre(of: .like, leading: group.leading) + SnapFooterActionGroup.iconSide / 2
        #expect(abs(group.separatorX - lastIcon - SnapFooterActionGroup.gap) < 0.5)
        #expect(abs(group.emotesLeadingInset - group.separatorX - SnapFooterActionGroup.emotesGap) < 0.5)
    }

    // MARK: - The actions and the counts

    @Test func eachIconDoesItsAction() {
        let group = makeGroup()
        var done: [SnapFooterActionGroup.Action] = []
        group.onAction = { done.append($0) }
        for element in group.actionElements { _ = element.accessibilityActivate() }
        #expect(done == [.share, .save, .comments, .like])
    }

    /// ♥ and 💬 count for real; ☆ is fake and stable per post; ↗ is the
    /// server's when it sends one, fake and stable otherwise.
    @Test func theCountsAreRealWhereTheServerHasThem() {
        let post = PostID("post-0042")
        #expect(SnapPageFooter.saveCountShown(on: post) == SnapPageFooter.saveCountShown(on: post))
        #expect(SnapPageFooter.shareCountShown(real: 87, on: post) == 87, "real when present")
        #expect(SnapPageFooter.shareCountShown(real: nil, on: post) == SnapPageFooter.shareCountShown(real: nil, on: post))
        let group = makeGroup()
        group.setCount(12_300, for: .like)
        group.setCount(340, for: .comments)
        #expect(group.count(for: .like) == 12_300 && group.count(for: .comments) == 340)
        #expect(group.actionElements[SnapFooterActionGroup.Action.like.rawValue].accessibilityValue?.isEmpty == false, "read with the icon")
    }

    /// The icons are controls on the black bar (#2777, role 1): the heart
    /// and the star fill when on.
    @Test func theHeartAndTheStarFillWhenOn() {
        typealias Group = SnapFooterActionGroup
        let restHeart = Group.image(for: .like, liked: false, saved: false)
        let likedHeart = Group.image(for: .like, liked: true, saved: false)
        #expect(restHeart?.renderingMode == .alwaysTemplate && likedHeart?.renderingMode == .alwaysOriginal)
        #expect(Group.image(for: .save, liked: false, saved: true)?.renderingMode == .alwaysOriginal, "gold")
        #expect(Group.label(for: .like, liked: true, saved: false) == "Liked")
        #expect(Group.label(for: .save, liked: false, saved: true) == "Saved")
    }

    /// 💬 shows the loaded comment count on the page that has the bar: the
    /// one-surface page (#2759), whose path returned before the count reached
    /// the bar (the owner, on the device, 2026-12-07).
    @Test func theCommentCountReachesTheBarOnTheOneSurfacePage() {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        chrome.configure(with: FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("tessa"), authorName: "Tessa", metaText: "", avatarURL: nil,
            caption: "c", mediaURL: URL(string: "https://example.test/p1.mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 0, cardMetrics: nil, authorHandle: "tessa"
        ))
        chrome.commentSurfaces.setOnePerPage(true, above: chrome.actionColumn.authorLine)
        let footer = SnapPageFooterView(caption: UIView())
        footer.setActionsInFooter(true)
        chrome.addSubview(footer)
        chrome.updateCommentStreams(FeedViewModel.CommentStreams(
            reactions: [], subtitles: [], commentCount: 27, isLoaded: true, everyCue: [], upNextID: nil
        ))
        #expect(footer.actionGroup.count(for: .comments) == 27)
    }

    // MARK: - Accessibility

    /// VoiceOver reads ↗ ☆ 💬 ♥ before the emotes, folded or not.
    @Test func voiceOverReadsTheFourIconsFoldedOrNot() {
        let footer = SnapPageFooterView(caption: UIView())
        footer.setActionsInFooter(true)
        let labels = { (footer.accessibilityElements ?? []).compactMap { ($0 as? NSObject)?.accessibilityLabel } }
        #expect(labels().prefix(4) == ["Share", "Save", "Comments", "Like"])
        #expect(footer.accessibilityElements?.last as? SnapFooterEmoteStrip === footer.emoteStrip)
        footer.actionGroup.setFold(forOffset: 3 * pitch)
        #expect(footer.actionGroup.actionElements.count == 4, "a folded icon stays an element")
    }

    // MARK: - The flag

    /// Flag off, the footer is today's: the field, no icons, the field's two
    /// states.
    @Test func flagOffTheFooterIsTodays() {
        let footer = SnapPageFooterView(caption: UIView())
        #expect(!footer.actionsInFooter)
        #expect(!footer.commentInput.isHidden)
        #expect(footer.emoteStrip.restNotches == nil)
        footer.setActionsInFooter(true)
        #expect(footer.commentInput.isHidden, "no field under the flag")
        #expect(footer.emoteStrip.restNotches == SnapFooterActionGroup.notches)
        footer.setActionsInFooter(false)
        #expect(!footer.commentInput.isHidden && footer.emoteStrip.restNotches == nil)
    }

    /// Every new post opens unfolded.
    @Test func aNewPostOpensUnfolded() {
        let footer = SnapPageFooterView(caption: UIView())
        footer.frame = CGRect(x: 0, y: 0, width: 390, height: 90)
        footer.setActionsInFooter(true)
        footer.prepare(for: PostID("post-a"))
        footer.emoteStrip.contentOffset = CGPoint(x: 2 * pitch, y: 0)
        footer.layoutIfNeeded()
        footer.prepare(for: PostID("post-b"))
        footer.layoutIfNeeded()
        #expect(footer.emoteStrip.contentOffset.x == 0)
        #expect(footer.actionGroup.fold == 0)
    }

    private func makeGroup() -> SnapFooterActionGroup {
        let group = SnapFooterActionGroup(frame: CGRect(x: 0, y: 0, width: 390, height: 80))
        group.reducesMotion = { false }
        group.leading = 16
        group.centerY = 40
        group.layoutIfNeeded()
        return group
    }
}
