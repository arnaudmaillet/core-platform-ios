import Testing
import UIKit
@testable import DesignSystem

/// The bar contract's factory (#1679): every item it makes carries its
/// identifier, an icon is a stock image item, a wide word is a plain view
/// whose bubble the bar draws.
@MainActor
struct BarItemsTests {
    @Test func anIconIsAStockImageItemWithItsIdentity() {
        var tapped = 0
        let item = BarItems.icon(id: "test.share", image: UIImage.symbol(named: PostActionSymbol.share), label: "Share") {
            tapped += 1
        }
        #expect(item.identifier == "test.share")
        #expect(item.customView == nil, "an icon in a custom view")
        #expect(item.image != nil)
        #expect(item.accessibilityLabel == "Share")
        #expect(item.primaryAction?.image == nil, "the action carries an image it would re-apply on fire")
        item.primaryAction?.performWithSender(nil, target: nil)
        #expect(tapped == 1)
    }

    /// The one item made without an identifier (#2878): the bar matches a
    /// new one with the old by its place, and morphs one into the other.
    @Test func aMorphingContainerHasNoIdentifierAndTakesTheBarsBubble() {
        let view = UILabel()
        let item = BarItems.morphingContainer(view: view)
        #expect(item.identifier == nil, "an identifier: the bar swaps a new instance in one frame")
        #expect(item.customView === view)
        #expect(!item.hidesSharedBackground, "no bubble from the bar")
    }

    @Test func anIconWithAMenuOpensIt() {
        let menu = UIMenu(children: [UIAction(title: "Report") { _ in }])
        let item = BarItems.icon(id: "test.more", image: UIImage(systemName: "ellipsis"), label: "More", menu: menu)
        #expect(item.identifier == "test.more")
        // The item keeps a copy of the menu.
        #expect(item.menu?.children.map(\.title) == ["Report"])
        #expect(item.customView == nil)
    }

    @Test func aTitleIsProminentOnlyWhenAsked() {
        let plain = BarItems.title(id: "test.message", title: "Message") {}
        let primary = BarItems.title(id: "test.follow", title: "Follow", prominent: true) {}
        #expect(plain.style == .plain)
        #expect(primary.style == .prominent)
        #expect(primary.identifier == "test.follow")
    }

    /// An icon at work (#3162): the loader comes and goes on the SAME item,
    /// which keeps its picture, its word and its identifier.
    @Test func anIconGoesBusyInPlace() {
        let image = UIImage(systemName: "bell")
        let item = BarItems.icon(id: "test.locate", image: image, label: "Locate") {}
        BarItems.setBusy(true, on: item, label: "Finding")
        #expect(item.customView?.accessibilityLabel == "Finding")
        #expect(item.accessibilityLabel == "Finding", "the item's words are read over its view's")
        #expect(item.customView?.intrinsicContentSize.width == BarItems.iconWidth, "another bubble")
        let loader = item.customView
        BarItems.setBusy(true, on: item, label: "Finding")
        #expect(item.customView === loader, "a second busy starts the loader again")
        BarItems.setBusy(false, on: item, label: "Finding")
        #expect(item.customView == nil && item.image == image)
        #expect(item.identifier == "test.locate" && item.accessibilityLabel == "Locate")
    }

    /// A control at work (#1775): the loader, under the control's own
    /// identifier so the bar morphs the word into it, turning on screen,
    /// read as what it is doing.
    @Test func aBusyItemIsTheLoaderUnderTheControlsIdentity() throws {
        let item = BarItems.busy(id: "test.save", label: "Saving")
        #expect(item.identifier == "test.save")
        let view = try #require(item.customView as? BarBusyView)
        #expect(view.accessibilityLabel == "Saving")
        view.frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        #expect(view.hitTest(CGPoint(x: 24, y: 24), with: nil) == nil, "a loader that takes taps")
        #expect(!view.debugIsLoading, "turning off screen (#580)")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(view)
        window.isHidden = false
        #expect(view.debugIsLoading)
        view.removeFromSuperview()
        #expect(!view.debugIsLoading)
    }

    /// A wide control at work (#1775): the loader in the glyph's place, no
    /// tap, the word kept.
    @Test func aBusyStretchedItemTurnsAndTakesNoTap() {
        var tapped = 0
        let made = BarItems.stretched(id: "test.mute", title: "Mute", image: UIImage(systemName: "bell"), busy: true) {
            tapped += 1
        }
        #expect(made.label.isBusy)
        #expect(made.label.title == "Mute")
        made.label.debugTap()
        #expect(tapped == 0, "a busy control took a tap")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        window.addSubview(made.label)
        window.isHidden = false
        #expect(made.label.debugIsLoading)
        made.label.removeFromSuperview()
        #expect(!made.label.debugIsLoading, "turning off screen (#580)")
    }

    /// R5: the wide item's bubble is the BAR's — no glass of its own — and
    /// its prominence is the bar's `.prominent`.
    @Test func aStretchedItemLetsTheBarDrawItsBubble() {
        var tapped = 0
        let made = BarItems.stretched(id: "test.follow", title: "Follow", prominent: true) { tapped += 1 }
        #expect(made.item.identifier == "test.follow")
        #expect(made.item.customView === made.label)
        #expect(!made.item.hidesSharedBackground, "the wide item draws a glass of its own")
        #expect(made.item.style == .prominent)
        #expect(!(made.item.customView is UIControl), "a control in the bar item")
        #expect(made.label.title == "Follow")
        #expect(made.label.accessibilityTraits.contains(.button))
        #expect(made.label.accessibilityActivate())
        made.label.debugTap()
        #expect(tapped == 2)
    }

    /// A glyph may lead the word; off, the tap does nothing and VoiceOver
    /// hears it as disabled.
    @Test func aStretchedItemTakesAGlyphAndAnOffState() {
        var tapped = 0
        let made = BarItems.stretched(id: "test.mute", title: "Mute", image: UIImage(systemName: "bell.slash")) {
            tapped += 1
        }
        #expect(made.label.image != nil)
        #expect(made.item.style == .plain)
        #expect(made.label.accessibilityLabel == "Mute")
        made.label.isEnabled = false
        made.label.debugTap()
        #expect(!made.label.accessibilityActivate())
        #expect(tapped == 0, "a disabled item answered")
        #expect(made.label.accessibilityTraits.contains(.notEnabled))
        made.label.isEnabled = true
        made.label.debugTap()
        #expect(tapped == 1)
        #expect(!made.label.accessibilityTraits.contains(.notEnabled))
    }

    /// Two stretched items share the bar's room by halves (#3164), whatever
    /// their words, and still do when a word or the bar's width changes.
    @Test func twoStretchedItemsShareTheBarByHalves() {
        let save = BarItems.stretched(id: "test.save", title: "Save", image: SaveStar.image(saved: false)) {}
        let share = BarItems.stretched(id: "test.share", title: "Share", image: AppSymbol.send.image(role: .control)) {}
        save.label.sharesWidth(with: share.label)
        let screen = UIViewController()
        screen.toolbarItems = [save.item, BarItems.separator(), share.item]
        let navigation = UINavigationController(rootViewController: screen)
        navigation.setToolbarHidden(false, animated: false)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 600))
        window.rootViewController = navigation
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        for width: CGFloat in [375, 320, 367, 440] {
            window.frame.size.width = width
            for word in ["Save", "Saved"] {
                save.label.title = word
                window.layoutIfNeeded()
                let left = save.label.convert(save.label.bounds, to: nil)
                let right = share.label.convert(share.label.bounds, to: nil)
                #expect(left.width > width / 4 && abs(left.width - right.width) < 0.5, "\(word) at \(width): \(left), \(right)")
                #expect(abs(left.minX - (width - right.maxX)) < 1, "the bar is not filled: \(left), \(right)")
            }
        }
    }

    /// The one that takes the place of the first (the bar morphs a new item
    /// from the old one) has its half at once, before any layout of its own.
    @Test func theNextStretchedItemTakesTheHalfOver() {
        let share = BarItems.stretched(id: "test.share", title: "Share") {}
        let save = BarItems.stretched(id: "test.save", title: "Save") {}
        save.label.sharesWidth(with: share.label)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        save.label.frame = CGRect(x: 0, y: 0, width: 200, height: 48)
        share.label.frame = CGRect(x: 200, y: 0, width: 100, height: 48)
        [save.label, share.label].forEach(window.addSubview)
        window.layoutIfNeeded()

        let saved = BarItems.stretched(id: "test.save", title: "Saved") {}
        saved.label.sharesWidth(with: share.label)
        let fitted = saved.label.systemLayoutSizeFitting(UIView.layoutFittingExpandedSize).width
        #expect(abs(fitted - 150) < 0.5, "\(fitted)")
    }

    /// Its word and its glyph stop growing at the size it is given (#3164).
    @Test func aStretchedItemStopsGrowingWhereToldTo() {
        TextSizeCeiling.$testing.withValue(.extraExtraExtraLarge) {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 200))
            window.traitOverrides.preferredContentSizeCategory = .extraExtraExtraLarge
            window.isHidden = false
            defer { window.isHidden = true }
            let star = SaveStar.image(saved: false)
            let free = BarItems.stretched(id: "test.free", title: "Save", image: star) {}.label
            let held = BarItems.stretched(id: "test.held", title: "Save", image: star, maximumTextSize: .extraLarge) {}.label
            for label in [free, held] {
                window.addSubview(label)
                label.frame = CGRect(x: 0, y: 0, width: 200, height: 48)
                label.layoutIfNeeded()
            }
            #expect(held.debugWordPointSize < free.debugWordPointSize)
            #expect(held.debugGlyphNaturalSize.width < free.debugGlyphNaturalSize.width)
        }
    }

    /// In a bar drawn smaller (`SnapReaderBar`, #3160), laid out larger by as
    /// much: the word is read at the app's size.
    @Test func aLabelInABarDrawnSmallerKeepsItsWordsSize() {
        let plain = StretchedBarLabel(title: "Save", ink: .label) {}
        let drawn = StretchedBarLabel(title: "Save", ink: .label) {}
        drawn.drawnScale = 0.8
        #expect(abs(drawn.debugWordPointSize * 0.8 - plain.debugWordPointSize) < 0.5, "\(drawn.debugWordPointSize)")
        #expect(abs(drawn.intrinsicContentSize.width * 0.8 - plain.intrinsicContentSize.width) < 2)
    }

    /// A field (#3090): the stretched item, its placeholder leading in its
    /// ground's ink (#3136), its touches short of the edge a back swipe starts from.
    @Test func aFieldLeadsItsPlaceholderAndLeavesTheBackSwipesEdge() {
        var tapped = 0
        let made = BarItems.field(id: "test.write", placeholder: "Add a comment…") { tapped += 1 }
        #expect(made.item.identifier == "test.write" && made.item.customView === made.label)
        #expect(!made.item.hidesSharedBackground && made.item.style == .plain)
        #expect(made.label.stretches && made.label.ink == PlaceholderInk.color(on: .page))
        let overMedia = BarItems.field(id: "test.media", placeholder: "Add a comment…", on: .media) {}
        #expect(overMedia.label.ink == PlaceholderInk.color(on: .media))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        window.addSubview(made.label)
        made.label.frame = CGRect(x: 16, y: 100, width: 280, height: 48)
        made.label.layoutIfNeeded()
        let words = made.label.debugWordFrame
        #expect(abs(words.minX - Spacing.md) < 0.5, "the placeholder starts at \(words.minX)")
        #expect(!made.label.point(inside: CGPoint(x: 4, y: 24), with: nil), "it takes the back swipe's touches")
        #expect(made.label.point(inside: CGPoint(x: 20, y: 24), with: nil))
        made.label.debugTap()
        #expect(tapped == 1)
    }

    /// Its word gone, a labeled item is its glyph in an icon's round bubble,
    /// and grows with a word again, in place.
    @Test func aLabeledItemWithNoWordIsARoundGlyph() {
        let made = BarItems.labeled(id: "test.read", title: "", image: UIImage(systemName: "bubble")) {}
        let round = BarItems.bubbleHeight - 2 * SelectorCapsuleMetrics.platterOverhang
        #expect(made.label.intrinsicContentSize.width == round)
        made.label.title = "1.2K"
        #expect(made.label.intrinsicContentSize.width > round)
        made.label.title = ""
        #expect(made.label.intrinsicContentSize.width == round)
    }

    /// The glyph is drawn at its own size (#3156), in the middle of its round
    /// button, with a word, without one and while the word comes and goes, up
    /// to the app's largest text. It was 16 pt wide for the 19 it needs.
    @Test(arguments: [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func aLabeledItemsGlyphIsNeverSqueezed(textSize: UIContentSizeCategory) throws {
        try TextSizeCeiling.$testing.withValue(textSize) {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 200))
            window.traitOverrides.preferredContentSizeCategory = textSize
            window.isHidden = false
            defer { window.isHidden = true }
            let made = BarItems.labeled(id: "test.read", title: "12", image: AppSymbol.commentOpen.image()) {}
            window.addSubview(made.label)
            @MainActor func glyphFrame() -> CGRect {
                made.label.frame = CGRect(
                    x: 16, y: 100, width: made.label.intrinsicContentSize.width, height: BarItems.bubbleHeight
                )
                made.label.layoutIfNeeded()
                return made.label.debugGlyphFrame
            }
            let natural = made.label.debugGlyphNaturalSize
            try #require(natural.width > 16, "guard: a glyph narrow enough for the old margins")
            for word in ["12", "", "1.2K", ""] {
                made.label.title = word
                let drawn = glyphFrame()
                #expect(abs(drawn.width - natural.width) < 0.5 && abs(drawn.height - natural.height) < 0.5,
                        "\"\(word)\": \(drawn.size), its own size is \(natural)")
                guard word.isEmpty else { continue }
                #expect(abs(drawn.midX - made.label.bounds.midX) < 0.5, "off centre: \(drawn)")
                #expect(made.label.bounds.width == BarItems.bubbleHeight - 2 * SelectorCapsuleMetrics.platterOverhang)
            }
            made.label.isBusy = true
            made.label.layoutIfNeeded()
            #expect(made.label.debugLoaderSize == AppLoaderView(size: .medium).intrinsicContentSize, "the loader in its place")
        }
    }

    /// Given less room than it needs, the glyph keeps its size and stands too
    /// close to the edge (#3156): a layout mistake that shows as one.
    @Test func aGlyphShortOfRoomKeepsItsSize() {
        let made = BarItems.labeled(id: "test.read", title: "1.2K", image: AppSymbol.commentOpen.image()) {}
        made.label.frame = CGRect(x: 0, y: 0, width: 36, height: BarItems.bubbleHeight)
        made.label.layoutIfNeeded()
        let natural = made.label.debugGlyphNaturalSize
        #expect(abs(made.label.debugGlyphFrame.width - natural.width) < 0.5, "\(made.label.debugGlyphFrame)")
    }

    /// A word with its glyph, not stretched: the bar's bubble, no control.
    @Test func aLabeledItemIsAPlainViewWithItsGlyph() {
        var tapped = 0
        let made = BarItems.labeled(id: "test.language", title: "en-US", image: UIImage(systemName: "globe"),
                                    textStyle: .footnote) { tapped += 1 }
        #expect(made.item.identifier == "test.language")
        #expect(made.item.customView === made.label)
        #expect(!made.item.hidesSharedBackground)
        #expect(!(made.item.customView is UIControl), "a control in the bar item")
        #expect(made.label.image != nil && made.label.title == "en-US")
        made.label.debugTap()
        #expect(tapped == 1)
    }

    /// A corner word (#2475): as wide as its word, never past its cap —
    /// a longer translation is truncated, not given more of the bar.
    @Test func aWordIsAsWideAsItsWordUpToItsCap() {
        let short = BarItems.word(id: "test.select", title: "Select", prominent: true, maximumWidth: 120) {}
        #expect(short.item.identifier == "test.select" && short.item.title == "Select")
        #expect(short.item.style == .prominent && short.item.customView === short.label)
        #expect(!(short.item.customView is UIControl), "a control in the bar item")
        let width = short.label.intrinsicContentSize.width
        #expect(width > 44 && width < 120, "Select is \(width)pt")
        // The bar's glass runs 4pt past the view on each side (probed).
        #expect(BarSelectorBudget.width(of: short.item) == width + 2 * SelectorCapsuleMetrics.platterOverhang,
                "the budget reads another width than drawn")

        let long = BarItems.word(id: "test.select", title: "Sélectionner plusieurs éléments", maximumWidth: 120) {}
        #expect(long.label.intrinsicContentSize.width == 120, "the cap did not hold")
    }

    /// Lent to the composer that rises from it (#3170): its glass and its
    /// words go, its room and its capsule stay known, and all comes back.
    @Test func aLentFieldDrawsNothingAndKeepsItsPlace() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        defer { window.isHidden = true }
        window.rootViewController = UIViewController()
        window.isHidden = false
        let made = BarItems.field(id: "test.write", placeholder: "Add a comment…") {}
        let field = made.label
        field.frame = CGRect(x: 30, y: 780, width: 280, height: 48)
        window.addSubview(field)
        field.layoutIfNeeded()
        let capsule = try #require(field.capsuleInWindow), words = try #require(field.restingWords)
        #expect(capsule.contains(field.frame) && words.text == "Add a comment…")
        #expect(words.leading == Spacing.md + field.frame.minX - capsule.minX)
        field.isLent = true
        #expect(made.item.hidesSharedBackground && !field.isAccessibilityElement)
        let hidden = field.subviews.filter { $0.isHidden }.count
        #expect(hidden == field.subviews.count && hidden > 0)
        #expect(field.frame.width == 280 && field.capsuleInWindow == capsule)
        field.isLent = false
        #expect(!made.item.hidesSharedBackground && field.isAccessibilityElement)
        #expect(field.subviews.filter { $0.isHidden }.isEmpty)
    }

    /// Under a finger UIKit swells what holds the field: it is drawn larger, and
    /// where it rests and where its words stand in it do not move (#3170).
    @Test func aSwollenFieldKnowsWhereItRests() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        defer { window.isHidden = true }
        window.rootViewController = UIViewController()
        window.isHidden = false
        let field = BarItems.field(id: "test.write", placeholder: "Add a comment…") {}.label
        let holder = UIView(frame: CGRect(x: 30, y: 780, width: 280, height: 48))
        field.frame = holder.bounds
        holder.addSubview(field)
        window.addSubview(holder)
        field.layoutIfNeeded()
        let rest = try #require(field.capsuleInWindow), lead = try #require(field.restingWords).leading
        #expect(field.capsuleAtRest == rest)
        holder.transform = CGAffineTransform(scaleX: 1.056, y: 1.056)
        let drawn = try #require(field.capsuleInWindow)
        #expect(drawn.height > rest.height + 2)
        let measured = try #require(field.capsuleAtRest)
        #expect(abs(measured.minX - rest.minX) < 0.01 && abs(measured.maxY - rest.maxY) < 0.01, "\(measured)")
        let pressed = try #require(field.restingWords).leading
        #expect(abs(pressed - lead) < 0.01, "its words moved with the finger")
    }

    /// In a bar drawn smaller (#3160, the reader's), it rests at the size it is
    /// drawn at, a finger on it or not: read at its own, the field came back
    /// 1.2 times too large and jumped (the owner's recordings, 2027-01-01).
    @Test(arguments: [1, 1.056]) func aFieldInASmallerBarRestsAsItIsDrawn(finger: CGFloat) throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        defer { window.isHidden = true }
        window.rootViewController = UIViewController()
        window.isHidden = false
        let field = BarItems.field(id: "test.write", placeholder: "Add a comment…") {}.label
        window.addSubview(field)
        let own = try #require(field.restingWords)
        let scale: CGFloat = 40 / 48
        field.drawnScale = scale
        let bar = UIView(frame: CGRect(x: 30, y: 780, width: 280, height: 48))
        field.frame = bar.bounds
        bar.addSubview(field)
        window.addSubview(bar)
        bar.transform = CGAffineTransform(scaleX: scale, y: scale)
        field.layoutIfNeeded()
        let drawn = try #require(field.capsuleInWindow)
        bar.transform = CGAffineTransform(scaleX: scale * finger, y: scale * finger)
        let rest = try #require(field.capsuleAtRest)
        #expect(abs(rest.width - drawn.width) < 0.01 && abs(rest.height - drawn.height) < 0.01, "\(rest)")
        #expect(abs(rest.minX - drawn.minX) < 0.01 && abs(rest.minY - drawn.minY) < 0.01, "\(rest)")
        // Its words: the size and the margin of a bar at its own size.
        let words = try #require(field.restingWords)
        let size = words.font.pointSize * words.scale
        // A scaled font is a whole size: 19 pt for 19.2.
        #expect(words.scale == scale && abs(size - own.font.pointSize) < 0.5, "\(size) for \(own.font.pointSize)")
        #expect(abs(words.leading - Spacing.md - (drawn.width - 280 * scale) / 2) < 0.5)
    }

    @Test func aContainerKeepsItsViewAndIdentity() {
        let view = UIView()
        let item = BarItems.container(id: BarItems.SharedID.walletBalance, view: view)
        #expect(item.customView === view)
        #expect(item.identifier == "shell.wallet-balance")
    }

    /// The gallery's and the writing page's: a count is another item under one
    /// name, so that the bar turns one into the other.
    @Test func draftsSayHowManyThereAre() {
        let none = BarItems.drafts(id: "x.drafts", count: 0) {}, three = BarItems.drafts(id: "x.drafts", count: 3) {}
        #expect(none.title == "Drafts" && three.title == "Drafts (3)")
        #expect(none.identifier == three.identifier)
    }
}
