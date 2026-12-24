import CoreModels
import DesignSystem
import PostGrid
@testable import PostSurfaces
import Testing
import ThreadKit
import UIKit
@testable import Feed

/// The media page under the default layout (#3044, #3056, the only one since
/// #3060): ♥ ☆ ↗ at the author line's end, the caption and the sound
/// bubble one 40 pt row. The comment row is the stack's toolbar
/// (`SnapPageToolbarTests`, #3090).
@MainActor
struct SnapMediaPageActionsTests {
    typealias Actions = SnapAuthorLineActions
    typealias Line = SnapAuthorLineView.Metrics

    // MARK: - Half the line, equal slots (2026-12-20)

    /// ♥ ☆ ↗ (the owner, 2026-12-21) share the screen's right half equally
    /// (#3056: 💬 left the line): each icon at the centre of its third,
    /// 24 pt, each target at least 44 pt; 💬 is hidden and takes no touch.
    @Test(arguments: [375, 440] as [CGFloat])
    func theActionsShareTheRightHalfEqually(_ screen: CGFloat) throws {
        let group = SnapAuthorLineActions()
        #expect(Actions.Action.allCases == [.like, .save, .share])
        let width = screen * Line.actionsShare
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
    @Test(arguments: [375, 440] as [CGFloat])
    func theWidestCountFitsUnderItsIcon(_ screen: CGFloat) {
        let shown = CGFloat(Actions.Action.allCases.count)
        let quarter = screen * Line.actionsShare / shown
        let font = Actions.countFont
        for digits in 1...12 {
            for digit in 1...9 {
                let value = Int(String(repeating: String(digit), count: digits))!
                let text = CountFormatter.compactString(for: value)
                let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
                #expect(width <= quarter, "\(screen) pt: \"\(text)\" is \(width) pt in a \(quarter) pt slot")
            }
        }
    }

    // MARK: - The width priority

    /// The actions keep the screen's right half on every phone, whatever the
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
            #expect(abs(group.bounds.width - width * Line.actionsShare) < 0.5)
            let name = chrome.debugFrame(of: line.nameLabel)
            #expect(name.maxX <= width / 2 - Line.actionsGap + 0.5, "the name runs under the actions: \(name)")
            #expect(name.maxX >= width / 2 - Line.actionsGap - 1, "the name is cut before its room ends: \(name)")
            names.append(name)
        }
        #expect(names[0] == names[1], "the name moved with the badge")
    }

    // MARK: - One height (#3151)

    /// The face and an action, an icon over its count, are the same height
    /// within a point, and the face's centre is the middle of what an action
    /// shows: from the heart's ink to its digits' foot.
    @Test func theFaceAndTheActionsReadAsOneHeight() throws {
        #expect(abs(Actions.blockHeight - Line.faceSide) <= 1, "an action is \(Actions.blockHeight) pt tall")
        let (chrome, _) = Self.page()
        let line = chrome.actionColumn.authorLine
        let group = try #require(line.actions)
        let icon = try #require(group.debugButton(.like))
        let top = icon.frame.midY - Actions.iconInk / 2
        let digits = try #require(group.subviews.compactMap { $0 as? UILabel }.first { $0.text == "309" })
        let foot = digits.frame.midY - Actions.countFont.lineHeight / 2 + Actions.countFont.ascender
        let centre = group.convert(CGPoint(x: 0, y: (top + foot) / 2), to: line).y
        #expect(abs(centre - line.face.frame.midY) <= 0.5, "the actions' middle is \(centre - line.face.frame.midY) pt off the face's")
    }

    /// The face grew upward (#3151): the line's foot stands where it did, one
    /// gap over the caption, which did not move.
    @Test func theLineStandsOnTheCaptionAsBefore() {
        let (chrome, _) = Self.page()
        let line = chrome.debugFrame(of: chrome.actionColumn.authorLine)
        #expect(abs(line.height - Line.faceSide) < 0.5)
        #expect(abs(chrome.debugCaptionFrame.minY - line.maxY - Line.captionGap) <= 1, "\(line) over \(chrome.debugCaptionFrame)")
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
        // The group on the screen's right half, past the line's end (2026-12-21).
        let lineFrame = chrome.debugFrame(of: line)
        #expect(abs(chrome.debugFrame(of: group).maxX - chrome.bounds.maxX) < 0.5)
        #expect(abs(lineFrame.maxX - chrome.debugSoundStationFrame.maxX) < 0.5)
        // Centred on the face.
        let face = chrome.debugFrame(of: line.avatarView)
        #expect(abs(chrome.debugFrame(of: group).midY - face.midY) < 0.5)
    }

    /// The caption's two lines and the sound bubble: one height, centred on
    /// one another (± 1 pt).
    @Test func theCaptionAndTheSoundShareOneHeight() {
        let (chrome, _) = Self.page()
        let caption = chrome.debugCaptionFrame
        let sound = chrome.debugSoundStationFrame
        #expect(abs(caption.height - SnapChromeView.rowSoundSide) <= 1, "the caption is \(caption.height) tall")
        #expect(abs(sound.height - caption.height) <= 1 && abs(sound.width - sound.height) < 0.5, "the bubble is \(sound)")
        #expect(abs(sound.midY - caption.midY) <= 1, "not centred: \(sound.midY) / \(caption.midY)")
    }

    /// A page without the footer in the same chrome (a text page, a spare
    /// chrome reused): the actions leave the line, the sound takes the
    /// band's square back and the caption its font's lines.
    @Test func aPageWithoutTheFooterTakesTheActionsBack() {
        let (chrome, footer) = Self.page()
        chrome.setActionsOnAuthorLine(false)
        SnapPageFooter.apply(to: chrome, shows: false, model: Self.model(name: "Bruno", comments: 2), likeCount: nil)
        chrome.layoutIfNeeded()
        #expect(footer.isHidden)
        #expect(chrome.actionColumn.authorLine.actions == nil)
        #expect(!chrome.actionColumn.actionsOnAuthorLine)
        #expect(abs(chrome.debugSoundStationFrame.width - SnapActionColumn.bubbleSize) < 0.5)
        let font = UIFont.appFont(forTextStyle: SnapCaptionComposer.CaptionRegister.textStyle)
        #expect(SnapCaptionComposer.CaptionRegister.lineHeight(tall: false) == font.lineHeight)
        #expect(abs(chrome.debugCaptionFrame.height - 2 * font.lineHeight) < 1)
        // And back: the same group returns.
        chrome.setActionsOnAuthorLine(true)
        SnapPageFooter.apply(to: chrome, shows: true, model: Self.model(name: "Bruno", comments: 2), likeCount: nil)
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

    /// ♥ counts for real; ☆ is fake and stable per post; ↗ is the server's
    /// when it sends one, fake and stable otherwise.
    @Test func theCountsAreRealWhereTheServerHasThem() {
        let post = PostID("post-0042")
        #expect(SnapPageFooter.saveCountShown(on: post) == SnapPageFooter.saveCountShown(on: post))
        #expect(SnapPageFooter.shareCountShown(real: 87, on: post) == 87, "real when present")
        #expect(SnapPageFooter.shareCountShown(real: nil, on: post) == SnapPageFooter.shareCountShown(real: nil, on: post))
        let group = SnapAuthorLineActions()
        group.setCount(12_300, for: .like)
        #expect(group.count(for: .like) == 12_300)
        #expect(group.actionElements[Actions.Action.like.rawValue].accessibilityValue?.isEmpty == false, "read with the icon")
    }

    /// The icons are controls (#2777, role 1): the heart and the star fill
    /// when on.
    @Test func theHeartAndTheStarFillWhenOn() {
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
        #expect(elements.count == 5)
        #expect(elements[1] as? SnapAuthorFollowBadge === line.followBadge)
        let labels = elements.dropFirst(2).compactMap { ($0 as? NSObject)?.accessibilityLabel }
        #expect(labels == ["Like", "Save", "Share"])
        #expect((group.accessibilityElements ?? []).count == 3, "the group reads more than ♥ ☆ ↗")
    }

    // MARK: - The top comment

    /// The top comment above the author line still opens the comments (the
    /// sheet's path, `onCommentsTapped`): the band's tap and the
    /// stream's. The actions' 44 pt targets (#3044) reach a few points past
    /// the line's top, never into the band beyond its bottom edge.
    @Test func theTopCommentOpensTheComments() throws {
        let (chrome, _) = Self.page()
        chrome.commentSurfaces.setOnePerPage(true, above: chrome.actionColumn.authorLine)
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

    // MARK: - The owner's adjustments (2026-12-21)

    /// The actions' group is the screen's right half, edge to edge: its
    /// icons centred on the half's axis (three quarters of the screen),
    /// whatever the line's insets.
    @Test(arguments: [375, 440] as [CGFloat])
    func theActionsAreCentredOnTheScreensRightHalf(_ width: CGFloat) throws {
        let (chrome, _) = Self.page(width: width)
        let line = chrome.actionColumn.authorLine
        line.drawAuthorFollow(.follow, animated: false)
        chrome.layoutIfNeeded()
        let group = try #require(line.actions)
        let frame = chrome.debugFrame(of: group)
        #expect(abs(frame.minX - width / 2) < 0.5 && abs(frame.maxX - width) < 0.5, "the group is \(frame)")
        let centres = Actions.Action.allCases.map { group.convert(CGPoint(x: group.restCentre(of: $0), y: 0), to: chrome).x }
        #expect(abs(centres[1] - width * 0.75) < 0.5, "the star is off the half's axis")
        #expect(abs((centres[1] - centres[0]) - (centres[2] - centres[1])) < 0.5, "the icons are not evenly spread")
    }

    /// The page strip stands midway between the caption's letters and the
    /// top of the toolbar's glass, the comment field's (#3090); without the
    /// footer it keeps its own line.
    @Test(arguments: [375, 440] as [CGFloat])
    func thePageStripIsMidwayBetweenTheCaptionAndTheField(_ width: CGFloat) throws {
        let (chrome, footer) = Self.page(width: width)
        chrome.layoutIfNeeded()
        footer.layoutIfNeeded()
        chrome.layoutIfNeeded()
        let strip = chrome.debugFrame(of: chrome.mediaPageBar)
        let caption = chrome.debugFrame(of: chrome.captionLabel)
        let letters = caption.maxY - SnapChromeGeometry.captionLetterDrop
        let fieldTop = chrome.layoutMarginsGuide.layoutFrame.maxY + SnapActionColumn.glassBelowMargins()
        #expect(abs((strip.midY - letters) - (fieldTop - strip.midY)) <= 1, "strip \(strip.midY), letters \(letters), field \(fieldTop)")
        SnapPageFooter.apply(to: chrome, shows: false, model: Self.model(name: "Bruno", comments: 2), likeCount: nil)
        chrome.layoutIfNeeded()
        let own = SnapChromeGeometry.pageBarCenterOffset(breathApplied: true)
        #expect(abs(chrome.debugFrame(of: chrome.mediaPageBar).midY - (chrome.layoutMarginsGuide.layoutFrame.maxY + own)) < 0.5)
    }

    /// A media page's chrome under #2651's layout, its footer applied as the
    /// screen applies it.
    private static func page(
        width: CGFloat = 393, name: String = "Bruno Costa", comments: Int64 = 2
    ) -> (SnapChromeView, SnapPageFooterView) {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.setLayout(.authorOnTop)
        let model = model(name: name, comments: comments)
        chrome.configure(with: model)
        chrome.actionColumn.authorLine.setAuthor(model, pipeline: nil)
        chrome.setActionsOnAuthorLine(true)
        SnapPageFooter.apply(to: chrome, shows: true, model: model, likeCount: 309)
        chrome.layoutIfNeeded()
        let footer = SnapPageFooter.installed(in: chrome)!
        footer.layoutIfNeeded()
        return (chrome, footer)
    }
}
