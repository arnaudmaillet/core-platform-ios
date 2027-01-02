import CoreModels
import DesignSystem
import PostGrid
@testable import PostSurfaces
import Testing
import ThreadKit
import UIKit
@testable import Feed

/// The media page under the default layout (#3044, #3056, the only one since
/// #3060): ♥ ☆ ↗ on the author line, before the sound's cover (#3157; the
/// block's places are `SnapMediaBlockTests`'). The comment row is the stack's toolbar
/// (`SnapPageToolbarTests`, #3090).
@MainActor
struct SnapMediaPageActionsTests {
    typealias Actions = SnapAuthorLineActions
    typealias Line = SnapAuthorLineView.Metrics

    // MARK: - Equal slots (2026-12-20)

    /// What a `screen` leaves the three actions (#3157): its right half less
    /// the cover's room and the half gap before it, never under their own
    /// pitch. Three slots and a half, an icon's half going under the cover's
    /// side.
    private static func actionsWidth(on screen: CGFloat) -> CGFloat {
        max(Actions.leastWidth, (screen / 2 - Line.coverRoom + Actions.iconInkWidth / 2) * 3 / 3.5)
    }

    /// ♥ ☆ ↗ (the owner, 2026-12-21) share their room equally
    /// (#3056: 💬 left the line): each icon at the centre of its third,
    /// 24 pt, each target at least 44 pt; 💬 is hidden and takes no touch.
    @Test(arguments: [320, 375, 440] as [CGFloat])
    func theActionsShareTheirRoomEqually(_ screen: CGFloat) throws {
        let group = SnapAuthorLineActions()
        #expect(Actions.Action.allCases == [.like, .save, .share])
        let width = Self.actionsWidth(on: screen)
        group.frame = CGRect(x: 0, y: 0, width: width, height: 48)
        group.layoutIfNeeded()
        let third = width / 3
        for (index, action) in Actions.Action.allCases.enumerated() {
            let centre = group.restCentre(of: action)
            #expect(abs(centre - (CGFloat(index) * third + third / 2)) < 0.5, "\(action) off its third")
            let button = try #require(group.debugButton(action))
            #expect(abs(button.center.x - centre) < 0.5 && !button.isHidden)
        }
        #expect(group.hitTest(CGPoint(x: width / 2, y: 24), with: nil) === group.debugButton(.save))
        #expect(Actions.iconSide == 24)
    }

    /// The widest count the formatter can write ("888M": one decimal under
    /// 10 of a unit, B for billions) fits under its icon, in its third, on
    /// the narrowest phone — the owner, 2026-12-20: the worst case must pass.
    @Test(arguments: [320, 375, 440] as [CGFloat])
    func theWidestCountFitsUnderItsIcon(_ screen: CGFloat) {
        let slot = Self.actionsWidth(on: screen) / CGFloat(Actions.Action.allCases.count)
        let font = Actions.countFont
        for digits in 1...12 {
            for digit in 1...9 {
                let value = Int(String(repeating: String(digit), count: digits))!
                let text = CountFormatter.compactString(for: value)
                let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
                #expect(width <= slot, "\(screen) pt: \"\(text)\" is \(width) pt in a \(slot) pt slot")
            }
        }
    }

    // MARK: - The width priority

    /// The actions keep their room on every phone, whatever the
    /// name; the name gives way before them, with the badge or without it.
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func theActionsKeepTheirWidthAndTheNameGivesWay(_ width: CGFloat) throws {
        let (chrome, _) = Self.page(width: width, name: "Maximiliana Rosalind Featherstonehaugh")
        let line = chrome.actionColumn.authorLine
        let group = try #require(line.actions)
        var names: [CGRect] = []
        for offer in [AuthorFollowOffer.follow, .following] {
            line.drawAuthorFollow(offer, animated: false)
            chrome.layoutIfNeeded()
            #expect(abs(group.bounds.width - Self.actionsWidth(on: width)) < 0.5)
            let name = chrome.debugFrame(of: line.nameLabel)
            #expect(name.maxX <= width / 2 - Line.actionsGap + 0.5, "the name runs under the actions: \(name)")
            #expect(name.maxX >= width / 2 - Line.actionsGap - 1, "the name is cut before its room ends: \(name)")
            names.append(name)
        }
        #expect(names[0] == names[1], "the name moved with the badge")
    }

    // MARK: - One height (#3151)

    /// The face and what is seen of an action are the same height within a
    /// point (#3157), and the face's centre is the middle of what an action
    /// shows: from the heart's ink to its digits' foot.
    @Test func theFaceAndTheActionsReadAsOneHeight() throws {
        let (chrome, _) = Self.page()
        let line = chrome.actionColumn.authorLine
        let group = try #require(line.actions)
        let icon = try #require(group.debugButton(.like))
        let top = icon.frame.midY - Actions.iconInk / 2
        let digits = try #require(group.subviews.compactMap { $0 as? UILabel }.first { $0.text == "309" })
        let foot = digits.frame.midY - Actions.countFont.lineHeight / 2 + Actions.countFont.ascender
        #expect(abs(foot - top - Line.faceSide) <= 1, "an action reads \(foot - top) pt tall")
        let centre = group.convert(CGPoint(x: 0, y: (top + foot) / 2), to: line).y
        #expect(abs(centre - line.face.frame.midY) <= 0.5, "the actions' middle is \(centre - line.face.frame.midY) pt off the face's")
    }

    // MARK: - The page

    /// The icons stand on the author line, at its trailing end; the footer draws nothing under the toolbar.
    @Test func theActionsStandOnTheAuthorLine() throws {
        let (chrome, footer) = Self.page()
        let line = chrome.actionColumn.authorLine
        let group = try #require(line.actions)
        #expect(group === footer.actionGroup, "a second group: its bindings are the footer's")
        #expect(group.superview === line)
        #expect(footer.subviews.isEmpty && !footer.isUserInteractionEnabled)
        #expect(chrome.actionColumn.actionsOnAuthorLine)
        let lineFrame = chrome.debugFrame(of: line)
        #expect(abs(lineFrame.maxX - chrome.debugSoundStationFrame.maxX) < 0.5)
        // Centred on the face.
        let face = chrome.debugFrame(of: line.avatarView)
        #expect(abs(chrome.debugFrame(of: group).midY - face.midY) < 0.5)
    }

    /// A page without the footer in the same chrome (a text page, a spare
    /// chrome reused): the actions leave the line and the sound takes the
    /// band's square back.
    @Test func aPageWithoutTheFooterTakesTheActionsBack() {
        let (chrome, footer) = Self.page()
        chrome.setActionsOnAuthorLine(false)
        SnapPageFooter.apply(to: chrome, shows: false, model: Self.model(name: "Bruno", comments: 2), likeCount: nil, othersLikes: nil)
        chrome.layoutIfNeeded()
        #expect(footer.isHidden)
        #expect(chrome.actionColumn.authorLine.actions == nil)
        #expect(!chrome.actionColumn.actionsOnAuthorLine)
        #expect(abs(chrome.debugSoundStationFrame.width - SnapActionColumn.bubbleSize) < 0.5)
        // And back: the same group returns.
        chrome.setActionsOnAuthorLine(true)
        SnapPageFooter.apply(to: chrome, shows: true, model: Self.model(name: "Bruno", comments: 2), likeCount: nil, othersLikes: nil)
        #expect(chrome.actionColumn.authorLine.actions === footer.actionGroup)
    }

    // MARK: - The actions and the counts

    @Test func eachIconDoesItsAction() {
        let group = SnapAuthorLineActions(frame: CGRect(x: 0, y: 0, width: 200, height: 48))
        var done: [Actions.Action] = []
        group.onAction = { done.append($0) }
        for element in group.actionElements { _ = element.accessibilityActivate() }
        #expect(done == [.like, .save, .share])
    }

    /// Under `-reaction-toggle` (#3084, the owner 2026-12-22), ♥'s tap plays
    /// no tick of its own: the stake session plays the like's haptic or the
    /// take-back's lighter one. ☆ and ↗ tick as before, and off the flag ♥
    /// does too.
    @Test func aToggledLikePlaysNoTickOfItsOwn() throws {
        let group = SnapAuthorLineActions(frame: CGRect(x: 0, y: 0, width: 200, height: 48))
        let heart = try #require(group.debugButton(.like))
        let star = try #require(group.debugButton(.save))
        group.likeReadsAsToggle = true
        #expect(HapticRecorder.recording { heart.sendActions(for: .primaryActionTriggered) }.isEmpty)
        #expect(HapticRecorder.recording { star.sendActions(for: .primaryActionTriggered) } == [.tick])
        group.likeReadsAsToggle = false
        #expect(HapticRecorder.recording { heart.sendActions(for: .primaryActionTriggered) } == [.tick])
    }

    /// ♥ counts for real; ☆ and ↗ read the one source a list's card reads
    /// (#3253): stable per post, the viewer's save in it, the server's share
    /// count when it sends one.
    @Test func theCountsAreTheListsOwn() {
        let post = PostID("post-0042")
        let others = PostOutwardCounts.saves(of: post, othersLikes: 9, isSaved: false)
        #expect(PostOutwardCounts.saves(of: post, othersLikes: 9, isSaved: true) == others + 1)
        #expect(PostOutwardCounts.shares(of: post, othersLikes: 9, real: 87) == 87)
        #expect(PostOutwardCounts.shares(of: post, othersLikes: 9) == PostOutwardCounts.shares(of: post, othersLikes: 9))
        let saving = SnapAuthorLineActions()
        saving.setOthersSaves(others)
        #expect(saving.count(for: .save) == others)
        saving.setSaved(true)
        #expect(saving.count(for: .save) == others + 1)
        saving.setSaved(false)
        #expect(saving.count(for: .save) == others)
        let group = SnapAuthorLineActions()
        group.setCount(12_300, for: .like)
        #expect(group.count(for: .like) == 12_300)
        #expect(group.actionElements[Actions.Action.like.rawValue].accessibilityValue?.isEmpty == false, "read with the icon")
    }

    /// Nobody liked it yet: no stand-in count either (#3108).
    @Test func aPostJustOutStartsAtZeroEverywhere() {
        let group = Self.page(likes: 0).1.actionGroup
        #expect([Actions.Action.like, .save, .share].map { group.count(for: $0) ?? 0 } == [0, 0, 0])
    }

    /// The icons are over media (#3282): one shape, filled, whose colour says the
    /// state; at rest the three take one ink, still or moving.
    @Test func theIconsAreFilledAndTheirColourSaysTheState() throws {
        for (action, symbol) in [(Actions.Action.like, AppSymbol.like), (.save, .save), (.share, .send)] {
            let still = try #require(Actions.image(for: action, liked: false, saved: false)?.pngData())
            let shape = symbol.filled.image(Actions.glyphConfiguration)?.withRenderingMode(.alwaysTemplate)
            #expect(still == shape?.pngData(), "\(action) is no fill at rest")
        }
        let group = SnapAuthorLineActions(frame: CGRect(x: 0, y: 0, width: 200, height: 48))
        for action in Actions.Action.allCases {
            let ink = group.debugButton(action)?.configuration?.baseForegroundColor
            #expect(ink == Actions.restInk, "\(action)")
        }
        let restHeart = Actions.image(for: .like, liked: false, saved: false)
        let likedHeart = Actions.image(for: .like, liked: true, saved: false)
        #expect(restHeart?.renderingMode == .alwaysTemplate && likedHeart?.renderingMode == .alwaysOriginal)
        #expect(Actions.image(for: .save, liked: false, saved: true)?.renderingMode == .alwaysOriginal, "gold")
        #expect(Actions.label(for: .like, liked: true, saved: false) == "Liked")
        #expect(Actions.label(for: .save, liked: false, saved: true) == "Saved")
    }

    // MARK: - Targets and VoiceOver

    /// Every action's target is at least 44 pt each way, and VoiceOver reads
    /// the author, Follow, then ♥ ☆ ↗ — no 💬 (#3056).
    @Test func targetsAre44AndVoiceOverReadsTheLineInOrder() throws {
        let (chrome, _) = Self.page()
        let line = chrome.actionColumn.authorLine
        line.drawAuthorFollow(.follow, animated: false)
        let group = try #require(line.actions)
        group.layoutIfNeeded()
        for action in Actions.Action.allCases {
            let button = try #require(group.debugButton(action))
            #expect(button.bounds.width >= 44 && button.bounds.height >= 44, "\(action)'s target is \(button.bounds.size)")
            // A tap on its centre is its own.
            #expect(group.hitTest(button.center, with: nil) === button)
        }
        let elements = line.accessibilityElements ?? []
        #expect(elements.count == 3)
        #expect(elements[1] as? SnapAuthorFollowBadge === line.followBadge)
        #expect(elements.last as? Actions === group)
        #expect(group.actionElements.map(\.accessibilityLabel) == ["Like", "Save", "Share"])
        for element in group.actionElements {
            let button = try #require(group.debugButton(element.action))
            let icon = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: group)
            #expect(element.accessibilityFrameInContainerSpace.contains(icon), "\(element.action) is spoken elsewhere")
            #expect(element.accessibilityContainer as? UIView === group)
        }
        #expect((group.accessibilityElements ?? []).count == 3, "the group reads more than ♥ ☆ ↗")
    }

    // MARK: - The top comment

    /// The top comment above the author line still opens the comments (the
    /// sheet's path, `onCommentsTapped`): the band's tap and the
    /// stream's. The actions' 44 pt targets (#3044) reach a few points past
    /// the line's top, never into the band beyond its bottom edge.
    @Test func theTopCommentOpensTheComments() throws {
        let (chrome, _) = Self.page()
        let reactions = ["okay this is gorgeous", "GG"].enumerated().map {
            TickerCommentModel(id: "c\($0.offset)", text: $0.element)
        }
        chrome.updateCommentStreams(FeedViewModel.CommentStreams(reactions: reactions, subtitles: [], commentCount: 2))
        chrome.layoutIfNeeded()
        var opened = 0
        chrome.onCommentsTapped = { opened += 1 }
        chrome.commentTicker.onTap?()
        chrome.subtitleView.onTap?()
        #expect(opened == 2)
        let ticker = chrome.debugCommentTicker
        try #require(!ticker.isHidden)
        let group = try #require(chrome.actionColumn.authorLine.actions)
        let band = chrome.debugFrame(of: ticker)
        for action in Actions.Action.allCases {
            let target = try #require(group.debugButton(action))
            let overlap = chrome.debugFrame(of: target).intersection(band)
            #expect(overlap.isNull || overlap.height < 6, "\(action)'s target covers the top comment: \(overlap)")
            #expect(!chrome.debugFrame(of: target).contains(CGPoint(x: band.midX, y: band.midY)))
        }
    }

    // MARK: - The page

    private static func model(name: String, comments: Int64) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("bruno"), authorName: name,
            metaText: "@bruno · 2h", avatarURL: nil, caption: "Tried the new ramen place. Worth the queue.",
            mediaURL: URL(string: "https://example.test/p1.mp4"), mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: 309,
            cardMetrics: PostCardMetrics(reactions: 3, comments: comments), authorHandle: "bruno"
        )
    }

    /// The page strip stands where #3056 put it, midway between the line the
    /// caption's letters ended on and the top of the toolbar's glass, the
    /// comment field's (#3090); without the footer it keeps its own line.
    @Test(arguments: [375, 440] as [CGFloat])
    func thePageStripKeepsItsLine(_ width: CGFloat) throws {
        let (chrome, footer) = Self.page(width: width)
        chrome.layoutIfNeeded()
        footer.layoutIfNeeded()
        chrome.layoutIfNeeded()
        let strip = chrome.debugFrame(of: chrome.mediaPageBar)
        let letters = chrome.layoutMarginsGuide.layoutFrame.maxY - SnapChromeGeometry.captionLettersAboveMargins()
        let fieldTop = chrome.layoutMarginsGuide.layoutFrame.maxY + SnapActionColumn.glassBelowMargins()
        #expect(abs((strip.midY - letters) - (fieldTop - strip.midY)) <= 1, "strip \(strip.midY), letters \(letters), field \(fieldTop)")
        SnapPageFooter.apply(to: chrome, shows: false, model: Self.model(name: "Bruno", comments: 2), likeCount: nil, othersLikes: nil)
        chrome.layoutIfNeeded()
        let own = SnapChromeGeometry.pageBarCenterOffset(breathApplied: true)
        #expect(abs(chrome.debugFrame(of: chrome.mediaPageBar).midY - (chrome.layoutMarginsGuide.layoutFrame.maxY + own)) < 0.5)
    }

    /// A media page's chrome under #2651's layout, its footer applied as the
    /// screen applies it.
    private static func page(
        width: CGFloat = 393, name: String = "Bruno Costa", comments: Int64 = 2, likes: Int64 = 309
    ) -> (SnapChromeView, SnapPageFooterView) {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.standColumn(forMedia: true)
        let model = model(name: name, comments: comments)
        chrome.configure(with: model)
        chrome.actionColumn.authorLine.setAuthor(model, pipeline: nil)
        chrome.setActionsOnAuthorLine(true)
        SnapPageFooter.apply(to: chrome, shows: true, model: model, likeCount: likes, othersLikes: likes)
        chrome.layoutIfNeeded()
        let footer = SnapPageFooter.installed(in: chrome)!
        footer.layoutIfNeeded()
        return (chrome, footer)
    }
}
