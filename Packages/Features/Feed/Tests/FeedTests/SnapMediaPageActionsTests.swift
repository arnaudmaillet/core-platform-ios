import CoreModels
import DesignSystem
import PostGrid
@testable import PostSurfaces
import Testing
import ThreadKit
import UIKit
@testable import Feed

/// The media page under the default layout (#3044, #3056, the only one since
/// #3060): ♥ ☆ ↗ on the author line after Follow, a comment row of glass at
/// the bottom — the field and the comments item —, the caption and the sound
/// bubble one 40 pt row.
@MainActor
struct SnapMediaPageActionsTests {
    typealias Fit = SnapAuthorLineFit
    typealias Actions = SnapAuthorLineActions
    typealias Line = SnapAuthorLineView.Metrics

    /// The line the actions beside Follow take: from the screen's middle
    /// to the line's end (2026-12-21).
    private static func actions(screen: CGFloat) -> CGFloat {
        Fit.actionsSpan(screenWidth: screen)
    }

    /// Follow's word, as the line measures it.
    private static var followWord: CGFloat {
        let button = AuthorFollowGlassButton(wording: .follow)
        button.show(.follow, animated: false)
        return button.intrinsicContentSize.width
    }

    private static func input(screen: CGFloat, name: CGFloat, follows: Bool = true) -> Fit.Input {
        Fit.Input(
            width: Fit.lineWidth(screenWidth: screen), face: Line.faceSide, faceGap: Line.faceGap, name: name,
            followWord: follows ? followWord : nil, followRound: Line.followHeight, followGap: Line.followGap,
            actions: actions(screen: screen), actionsGap: Line.actionsGap
        )
    }

    /// The width the line's pieces take for `result`.
    private static func used(_ input: Fit.Input, _ result: Fit.Result) -> CGFloat {
        let follow: CGFloat = switch result.follow {
        case .none: 0
        case .word: input.followGap + (input.followWord ?? 0)
        case .round: input.followGap + input.followRound
        }
        return input.face + input.faceGap + result.nameWidth + follow + input.actionsGap + input.actions
    }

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

    // MARK: - The width priority (pure)

    /// The actions keep their width on every phone, whatever the name: the
    /// line never overflows, so nothing of them is cut; the name gives way.
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func theActionsKeepTheirWidthAndTheNameGivesWay(_ screen: CGFloat) {
        for name in [30, 88, 140, 260] as [CGFloat] {
            for follows in [true, false] {
                let input = Self.input(screen: screen, name: name, follows: follows)
                let result = Fit.resolve(input)
                #expect(Self.used(input, result) <= input.width + 0.5, "\(screen) pt, a \(name) pt name overflows")
                #expect(result.nameWidth <= name)
                #expect(result.truncatesName == (result.nameWidth < name - 0.5))
            }
        }
    }

    /// A long name: with the actions on half the line, the round Follow on
    /// every phone; the word only where it leaves the name its floor.
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func aLongNameFoldsFollowOnANarrowPhone(_ screen: CGFloat) {
        let result = Fit.resolve(Self.input(screen: screen, name: 240))
        #expect(result.follow == .round, "\(screen) pt: \(result)")
        #expect(result.follow != .none)
        #expect(result.truncatesName)
        #expect(result.nameWidth >= Fit.nameFloor || result.follow == .round, "the word left the name under its floor")
    }

    /// A short name keeps the word where the left half has room for both;
    /// on a 375 pt phone, with the actions on half the line, the word does
    /// not fit beside even a short name, and Follow is round (2026-12-20).
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func aShortNameKeepsTheWordWhereItFits(_ screen: CGFloat) {
        let result = Fit.resolve(Self.input(screen: screen, name: 40))
        #expect(result.follow == (screen == 375 ? .round : .word), "\(screen) pt: \(result)")
        #expect(!result.truncatesName)
    }

    /// With no Follow (followed, the viewer's own post), the name takes the
    /// room Follow had.
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func withNoFollowTheNameTakesItsRoom(_ screen: CGFloat) {
        let without = Fit.resolve(Self.input(screen: screen, name: 400, follows: false))
        let with = Fit.resolve(Self.input(screen: screen, name: 400))
        #expect(without.follow == .none)
        #expect(without.nameWidth > with.nameWidth)
        let input = Self.input(screen: screen, name: 400, follows: false)
        #expect(abs(Self.used(input, without) - input.width) < 0.5, "the name did not take the room")
    }

    // MARK: - The fold's threshold

    /// Follow folds exactly when its word would leave a name that needs
    /// more than the floor under it; a name shorter than the floor that fits
    /// beside the word keeps it.
    @Test func followFoldsAtTheNamesFloor() {
        func input(room besideWord: CGFloat, name: CGFloat) -> Fit.Input {
            // A line whose name has `besideWord` beside the word.
            let fixed: CGFloat = 36 + 8 + 12 + 70 + 12 + 136
            return Fit.Input(width: fixed + besideWord, face: 36, faceGap: 8, name: name, followWord: 70,
                             followRound: 34, followGap: 12, actions: 136, actionsGap: 12)
        }
        let floor = Fit.nameFloor
        #expect(Fit.resolve(input(room: floor, name: 200)).follow == .word, "at the floor, the word")
        #expect(Fit.resolve(input(room: floor - 0.5, name: 200)).follow == .round, "under it, the round button")
        #expect(Fit.resolve(input(room: 60, name: 50)).follow == .word, "a short name that fits keeps the word")
        #expect(Fit.resolve(input(room: 60, name: 61)).follow == .round)
        let folded = Fit.resolve(input(room: floor - 1, name: 200))
        #expect(abs(folded.nameWidth - (floor - 1 + 70 - 34)) < 0.5, "the round button gave the name its room")
    }

    /// The floor holds about 8 characters and an ellipsis at the name's
    /// size (the owner's ~88 pt).
    @Test func theFloorHoldsAboutEightCharacters() {
        let font = UIFont.scaledFont(forTextStyle: Line.nameTextStyle, weight: Line.nameWeight)
        let eight = ("Bruno Co…" as NSString).size(withAttributes: [.font: font]).width
        #expect(eight <= Fit.nameFloor + 0.5, "8 characters measure \(eight) pt")
        #expect(eight >= Fit.nameFloor - 24, "the floor holds far more than 8 characters: \(eight) pt")
    }

    // MARK: - The page

    /// The icons stand on the author line, at its trailing end, after
    /// Follow; the footer holds the comment row alone.
    @Test func theActionsStandOnTheAuthorLine() throws {
        let (chrome, footer) = Self.page()
        let line = chrome.actionColumn.authorLine
        let group = try #require(line.actions)
        #expect(group === footer.actionGroup, "a second group: its bindings are the footer's")
        #expect(group.superview === line)
        #expect(footer.subviews.map(ObjectIdentifier.init) == [ObjectIdentifier(footer.commentBar)])
        #expect(chrome.actionColumn.actionsOnAuthorLine)
        // The group on the screen's right half, past the line's end (2026-12-21).
        let lineFrame = chrome.debugFrame(of: line)
        #expect(abs(chrome.debugFrame(of: group).maxX - chrome.bounds.maxX) < 0.5)
        #expect(abs(lineFrame.maxX - chrome.debugSoundStationFrame.maxX) < 0.5)
        #expect(abs(lineFrame.width - Fit.lineWidth(screenWidth: chrome.bounds.width)) < 0.5)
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

    /// The comments item shows the loaded comment count on the page that has
    /// the row: the one-surface page (#2759), whose path returned before the
    /// count reached the bar (the owner, on the device, 2026-12-07).
    @Test func theCommentCountReachesTheRowOnTheOneSurfacePage() {
        let (chrome, footer) = Self.page(comments: 0)
        chrome.commentSurfaces.setOnePerPage(true, above: chrome.actionColumn.authorLine)
        chrome.updateCommentStreams(FeedViewModel.CommentStreams(
            reactions: [], subtitles: [], commentCount: 27, isLoaded: true, everyCue: [], upNextID: nil
        ))
        #expect(footer.commentBar.countText == "27")
    }

    // MARK: - Follow's round face

    /// Folded, Follow is the round person-plus glyph on the same glass, and
    /// VoiceOver still says "Follow"; a request hides it, folded or not
    /// (the line says "Requested", 2026-12-19).
    @Test func theRoundFollowIsThePersonPlusAndSaysFollow() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let button = AuthorFollowGlassButton(wording: .follow)
        window.addSubview(button)
        button.personName = "Bruno Costa"
        button.show(.followBack, animated: false)
        let label = button.accessibilityLabel
        button.setFolded(true)
        #expect(button.face == .glyph(.signup))
        #expect(button.configuration?.attributedTitle == nil)
        #expect(button.accessibilityLabel == label && label == "Follow Bruno Costa")
        #expect(button.wearsGlass)
        #expect(button.showsRoundFace)
        button.show(.requested, animated: false)
        #expect(button.isHidden, "a Requested state on the folded Follow")
        button.show(.follow, animated: false)
        #expect(button.face == .glyph(.signup))
        button.setFolded(false)
        #expect(button.face == .word("Follow"))
    }

    /// On a 375 pt phone, a long name folds Follow on the line itself.
    @Test func aLongNameOnANarrowPhoneFoldsFollow() {
        let (chrome, _) = Self.page(width: 375, name: "Maximiliana Rosalind Featherstonehaugh")
        let line = chrome.actionColumn.authorLine
        line.drawAuthorFollow(.follow, animated: false)
        chrome.layoutIfNeeded()
        line.layoutIfNeeded()
        #expect(line.followButton.isFolded, "a long name kept the word on a 375 pt phone")
        // The actions stand whole: the screen's right half (2026-12-21).
        #expect(abs((line.actions?.bounds.width ?? 0) - chrome.bounds.width * Line.actionsShare) < 0.5)
    }

    // MARK: - Targets and VoiceOver

    /// Every action's target is at least 44 pt each way, and VoiceOver reads
    /// the author, Follow, then ♥ ☆ ↗ — no 💬 (#3056).
    @Test func targetsAre44AndVoiceOverReadsTheLineInOrder() throws {
        let (chrome, footer) = Self.page()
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
        #expect(elements[1] as? AuthorFollowGlassButton === line.followButton)
        let labels = elements.dropFirst(2).compactMap { ($0 as? NSObject)?.accessibilityLabel }
        #expect(labels == ["Like", "Save", "Share"])
        #expect((group.accessibilityElements ?? []).count == 3, "the group reads more than ♥ ☆ ↗")
        #expect((footer.accessibilityElements ?? []).count == 2, "the footer reads more than its comment row")
    }

    // MARK: - The comment row (#3056)

    /// The bottom of the page is the comment row: the field "Add a comment…"
    /// (no count) and the comments item trailing,
    /// together the span from the caption's edge to the author line's end,
    /// centred on the bar's line; the item hugs its content, a 44 pt target
    /// at least; both are the page's controls, not playback's.
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func theCommentRowIsThePagesBottom(_ width: CGFloat) throws {
        let (chrome, footer) = Self.page(width: width)
        let bar = footer.commentBar
        #expect(bar.superview === footer && !bar.isHidden)
        bar.layoutIfNeeded()
        #expect(bar.field.text == "Add a comment…", "the field reads more than its words")
        #expect(bar.countText == "2")
        let field = chrome.debugFrame(of: bar.field)
        let item = chrome.debugFrame(of: bar.commentsItem)
        let line = chrome.debugFrame(of: chrome.actionColumn.authorLine)
        #expect(abs(field.minX - chrome.debugCaptionFrame.minX) < 0.5, "the field is off the caption's edge")
        #expect(abs(item.maxX - line.maxX) < 0.5, "the item does not end with the author line")
        #expect(abs(item.minX - field.maxX - SnapFooterCommentBar.Metrics.gap) < 0.5, "not one gap between the drops")
        #expect(abs(field.width + SnapFooterCommentBar.Metrics.gap + item.width - (line.maxX - field.minX)) < 0.5)
        #expect(field.height == SnapFooterCommentBar.Metrics.height && item.height == field.height)
        #expect(item.width >= 44 && item.width < field.width, "the item does not hug its content: \(item)")
        #expect(abs(field.midY - item.midY) < 0.5)
        #expect(abs(chrome.debugFrame(of: bar).midY - chrome.debugFrame(of: footer).minY - footer.rowCenterY) <= 0.5,
                "off the bar's line")
        for drop in [bar.field, bar.commentsItem] {
            #expect(footer.interactionRoots.contains { $0 === drop }, "a tap on a drop toggles playback")
            #expect(chrome.interactionRoots.contains { $0 === drop })
            // 44 pt tall to the touch, inside the row's frame.
            #expect(drop.point(inside: CGPoint(x: drop.bounds.width - 2, y: -1.5), with: nil))
        }
        #expect(!bar.wearsGlass, "the glass was made off screen")
    }

    /// The item's count: compact, none at 0 (the glyph alone, a 44 pt
    /// circle); the comments loaded update it; the field shows none.
    @Test func theCommentsItemsCountIsCompactAndHiddenAtZero() throws {
        let (_, footer) = Self.page(comments: 0)
        let bar = footer.commentBar
        #expect(bar.countText == nil && bar.commentsItem.accessibilityValue == nil)
        #expect(bar.commentsItemWidth == 44)
        footer.setCommentCount(1_240)
        let text = CountFormatter.compactString(for: 1_240)
        #expect(bar.countText == text && bar.commentsItem.accessibilityValue == "\(text) comments")
        #expect(bar.commentsItemWidth > 44)
        footer.setCommentCount(1)
        #expect(bar.countText == "1" && bar.commentsItem.accessibilityValue == "1 comment")
        #expect(bar.field.text == "Add a comment…" && bar.field.accessibilityValue == nil)
    }

    /// The field's tap is the quick composer's, the item's the sheet's —
    /// once each, never crossed; VoiceOver's activation does the same.
    @Test func theFieldComposesAndTheItemOpensTheSheet() throws {
        var composes = 0
        var sheets = 0
        let (_, footer) = Self.page(
            onCommentsTap: { composes += 1 }, onCommentsSheet: { sheets += 1 }
        )
        let bar = footer.commentBar
        bar.field.debugTap()
        #expect(composes == 1 && sheets == 0)
        bar.commentsItem.debugTap()
        #expect(composes == 1 && sheets == 1)
        _ = bar.field.accessibilityActivate()
        _ = bar.commentsItem.accessibilityActivate()
        #expect(composes == 2 && sheets == 2)
    }

    /// VoiceOver: "Add a comment" (button), then "Comments" (button, the
    /// count as its value) — the footer's only elements, in that order.
    @Test func voiceOverReadsTheFieldThenTheComments() throws {
        let (_, footer) = Self.page()
        let bar = footer.commentBar
        let elements = footer.accessibilityElements ?? []
        #expect(elements.count == 2)
        #expect(elements.first as? SnapFooterGlassDrop === bar.field)
        #expect(elements.last as? SnapFooterGlassDrop === bar.commentsItem)
        for drop in [bar.field, bar.commentsItem] {
            #expect(drop.isAccessibilityElement && drop.accessibilityTraits.contains(.button))
        }
        #expect(bar.field.accessibilityLabel == "Add a comment" && bar.field.accessibilityValue == nil)
        #expect(bar.commentsItem.accessibilityLabel == "Comments")
        #expect(bar.commentsItem.accessibilityValue == "2 comments")
    }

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
    /// whatever the line's insets; Follow's bubble is as tall as the face.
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
        #expect(abs(line.followButton.bounds.height - Line.faceSide) < 0.5, "Follow is not the face's height")
    }

    /// The page strip stands midway between the caption's letters and the
    /// comment field's top; without the footer it keeps its own line.
    @Test(arguments: [375, 440] as [CGFloat])
    func thePageStripIsMidwayBetweenTheCaptionAndTheField(_ width: CGFloat) throws {
        let (chrome, footer) = Self.page(width: width)
        chrome.layoutIfNeeded()
        footer.layoutIfNeeded()
        chrome.layoutIfNeeded()
        let bar = footer.commentBar
        let strip = chrome.debugFrame(of: chrome.mediaPageBar)
        let caption = chrome.debugFrame(of: chrome.captionLabel)
        let letters = caption.maxY - SnapChromeGeometry.captionLetterDrop
        let fieldTop = chrome.debugFrame(of: bar.field).minY
        #expect(abs((strip.midY - letters) - (fieldTop - strip.midY)) <= 1, "strip \(strip.midY), letters \(letters), field \(fieldTop)")
        SnapPageFooter.apply(to: chrome, shows: false, model: Self.model(name: "Bruno", comments: 2), likeCount: nil)
        chrome.layoutIfNeeded()
        let own = SnapChromeGeometry.pageBarCenterOffset(breathApplied: true)
        #expect(abs(chrome.debugFrame(of: chrome.mediaPageBar).midY - (chrome.layoutMarginsGuide.layoutFrame.maxY + own)) < 0.5)
    }

    /// A media page's chrome under #2651's layout, its footer applied as the
    /// screen applies it.
    private static func page(
        width: CGFloat = 393, name: String = "Bruno Costa", comments: Int64 = 2,
        onCommentsTap: @escaping () -> Void = {}, onCommentsSheet: @escaping () -> Void = {}
    ) -> (SnapChromeView, SnapPageFooterView) {
        let chrome = SnapChromeView(frame: CGRect(x: 0, y: 0, width: width, height: 852))
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.setLayout(.authorOnTop)
        let model = model(name: name, comments: comments)
        chrome.configure(with: model)
        chrome.actionColumn.authorLine.setAuthor(model, pipeline: nil)
        chrome.setActionsOnAuthorLine(true)
        SnapPageFooter.apply(
            to: chrome, shows: true, model: model, likeCount: 309, onCommentsTap: onCommentsTap,
            onCommentsSheet: onCommentsSheet
        )
        chrome.layoutIfNeeded()
        let footer = SnapPageFooter.installed(in: chrome)!
        footer.layoutIfNeeded()
        return (chrome, footer)
    }
}
