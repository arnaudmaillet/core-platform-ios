import DesignSystem
import Testing
import UIKit
@testable import ThreadKit

/// One field from the bar to the keys and back, never under the keys (#3170).
@MainActor
struct QuickComposerRiseTests {
    /// The bar's field as the composer sees it.
    private final class BarField: UIView, LentField {
        let ink = UIColor.secondaryLabel
        /// The bar's glass reaches past the view.
        var capsuleInWindow: CGRect? { window.map { convert(bounds.insetBy(dx: -5, dy: 0), to: $0) } }
        var wordsScale: CGFloat = 1
        var restingWords: LentFieldWords? {
            let font = UIFont.appFont(forTextStyle: .body)
            return LentFieldWords(
                text: "Add a comment…", font: font.withSize(font.pointSize / wordsScale), ink: ink, leading: 17,
                scale: wordsScale
            )
        }
        var isLent = false
    }

    @MainActor private struct Stage {
        let window: UIWindow
        let field: BarField
        let composer: QuickComposer
        var capsule: CGRect { field.capsuleInWindow ?? .zero }

        init(rightToLeft: Bool = false) {
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
            window.rootViewController = UIViewController()
            window.makeKeyAndVisible()
            field = BarField(frame: CGRect(x: 33, y: 798, width: 280, height: 48))
            window.addSubview(field)
            composer = QuickComposer(followsSystemKeyboard: false)
            if rightToLeft { composer.host.semanticContentAttribute = .forceRightToLeft }
        }

        /// The composer's field as laid out and moved, in the window.
        var standing: CGRect { composer.bar.field.convert(composer.bar.field.bounds, to: window) }

        /// What reads as a placeholder: the resting words, the composer's.
        var words: (resting: CGFloat, own: CGFloat) {
            (composer.bar.docking.words.alpha, composer.bar.placeholderLabel.alpha)
        }

        func expectInTheBar(_ comment: Comment) {
            let off = [
                standing.minX - capsule.minX, standing.maxX - capsule.maxX,
                standing.minY - capsule.minY, standing.maxY - capsule.maxY,
            ]
            #expect(off.allSatisfy { abs($0) < 0.5 }, "\(comment): \(standing) for \(capsule)")
            #expect(words == (1, 0), "\(comment): \(words)")
            #expect(composer.bar.leadingBubble.effect == nil && composer.bar.leadingContent.alpha == 0)
            #expect(composer.bar.block.end.alpha == 0 && composer.bar.debugTrailingItem == nil && composer.bar.ownBubbleGlass.effect == nil)
            #expect(!composer.accessoryRow.isShown)
            #expect(field.isLent, "\(comment): two fields in the bar")
        }
    }

    /// The same view from the bar to the keys and back, over the bar's own
    /// capsule at each end; that one draws nothing meanwhile.
    @Test func oneFieldGoesUpAndComesBack() {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let composer = stage.composer, field = composer.bar.field
        composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.expectInTheBar("opened")
        #expect(field.effect is UIGlassEffect, "the words stand without their capsule")

        composer.debugKeys(up: true)
        #expect(composer.bar.field === field && stage.field.isLent)
        #expect(stage.words == (0, 1), "\(stage.words)")
        #expect(abs(composer.bar.frame.minX - ComposerBlock.margin) < 0.5)
        #expect(abs(stage.window.bounds.width - composer.bar.frame.maxX - ComposerBlock.margin) < 0.5)
        #expect(composer.rider.transform == .identity, "the field is off its place over the keys")
        #expect(composer.bar.leadingContent.alpha == 1 && composer.accessoryRow.isShown)

        composer.debugKeys(up: false)
        #expect(composer.bar.field === field)
        stage.expectInTheBar("closed")
        composer.debugKeysDidHide()
        #expect(!composer.isPresented && !stage.field.isLent)
        #expect(composer.bar.docking.height == nil && stage.words == (0, 1), "the next composer starts docked")
    }

    /// The way down ends once: the capsule has the bar's edges when the keys
    /// leave it there, not when they are gone (it slid 4 pt more).
    @Test func itHasTheBarsShapeWhenItLands() throws {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let composer = stage.composer
        composer.present(for: "p1", in: stage.window, from: stage.field)
        composer.debugKeys(up: true)
        stage.window.layoutIfNeeded()
        composer.debugKeys(up: false, duration: 0.3833)
        let layer = composer.bar.layer
        let shapes = (layer.animationKeys() ?? []).filter { $0.hasPrefix("bounds.size") }
        let durations = shapes.compactMap { layer.animation(forKey: $0)?.duration }
        let lasts = try #require(durations.max())
        #expect(lasts > 0.1 && lasts < 0.3, "the shape goes on for \(lasts) s of the keys' 0.38")
    }

    /// Its capsule is the bar's in a right-to-left language too.
    @Test func itStandsOverTheBarsFieldRightToLeft() {
        let stage = Stage(rightToLeft: true)
        defer { stage.window.isHidden = true }
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        let standing = stage.standing
        #expect(abs(standing.minX - stage.capsule.minX) < 0.5 && abs(standing.maxX - stage.capsule.maxX) < 0.5)
    }

    /// Words drawn smaller than their font (the reader's bar, #3160) are drawn
    /// as the bar draws them, held where it holds them: in the very font at its
    /// own size they were 2 % wider, and shrank once the bar's were back.
    @Test(arguments: [false, true]) func itsWordsAreDrawnAsTheBars(rightToLeft: Bool) throws {
        let stage = Stage(rightToLeft: rightToLeft)
        defer { stage.window.isHidden = true }
        // The composer's own views too, as a right-to-left app's.
        if rightToLeft { stage.window.traitOverrides.layoutDirection = .rightToLeft }
        stage.field.wordsScale = 40 / 48
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        for comment: Comment in ["opened", "closed"] {
            let label = stage.composer.bar.docking.words, resting = try #require(stage.field.restingWords)
            let drawn = label.convert(label.bounds, to: stage.window)
            let wide = (resting.text as NSString).size(withAttributes: [.font: resting.font]).width * resting.scale
            #expect(label.font == resting.font && abs(drawn.width - wide) < 1, comment)
            let lead = rightToLeft ? stage.capsule.maxX - drawn.maxX : drawn.minX - stage.capsule.minX
            #expect(abs(lead - resting.leading) < 0.5, "\(comment): \(lead)")
            #expect(abs(drawn.midY - stage.capsule.midY) < 0.5, comment)
            stage.composer.debugKeys(up: true)
            stage.composer.debugKeys(up: false)
        }
    }

    /// A bar laid out anew meanwhile (its count arrived): it comes back to
    /// where that field is now.
    @Test func itComesBackToWhereTheFieldIsNow() {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.composer.debugKeys(up: true)
        stage.field.frame = CGRect(x: 33, y: 798, width: 262, height: 48)
        stage.composer.debugKeys(up: false)
        stage.expectInTheBar("closed")
    }

    /// Several lines come back in the bar's one capsule, and out of it again.
    @Test func aLongDraftLeavesAndComesBackInOneCapsule() {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let composer = stage.composer
        composer.present(for: "p1", in: stage.window, from: stage.field)
        composer.debugKeys(up: true)
        composer.bar.draftText = QuickComposer.demoLongDraft
        composer.host.layoutIfNeeded()
        let tall = stage.standing.height
        #expect(tall > stage.capsule.height + 10)
        composer.debugKeys(up: false)
        stage.expectInTheBar("closed with a draft")
        #expect(composer.bar.textView.alpha == 0, "the draft shows in the bar's field")
        composer.debugKeysDidHide()

        composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.expectInTheBar("opened with a draft")
        composer.debugKeys(up: true)
        #expect(composer.bar.draftText == QuickComposer.demoLongDraft && composer.bar.textView.alpha == 1)
        #expect(abs(stage.standing.height - tall) < 0.5)
    }

    /// A touch on the field on its way down brings it back up: the same
    /// composer, whatever UIKit says of the keys that were going.
    @Test func aTouchOnTheFieldOnItsWayDownTurnsItRound() {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let composer = stage.composer
        var states: [Bool] = []
        composer.onPresentedChange = { states.append($0) }
        composer.present(for: "p1", in: stage.window, from: stage.field)
        composer.debugKeys(up: true)
        composer.debugKeys(up: false)
        composer.debugTouch(at: CGPoint(x: 200, y: 200))
        #expect(composer.isLeaving, "a touch on the page brought it back")
        let onTheField = CGPoint(x: stage.capsule.midX, y: stage.capsule.midY)
        #expect(composer.debugHitTest(onTheField) === composer.host, "its field takes the keys unheard")
        composer.debugTouch(at: onTheField)
        composer.debugKeysDidHide()
        #expect(composer.isPresented && stage.field.isLent, "it closed under the finger")
        composer.debugKeys(up: true)
        #expect(stage.words == (0, 1) && composer.accessoryRow.isShown && states == [true])
    }

    /// Asked for again on its way down: the same post turns it round, another
    /// one starts from its own field.
    @Test func itIsAskedForAgainOnItsWayDown() {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        let composer = stage.composer
        composer.present(for: "p1", in: stage.window, from: stage.field)
        composer.debugKeys(up: true)
        composer.debugKeys(up: false)
        composer.present(for: "p1", in: stage.window, from: stage.field)
        #expect(!composer.isLeaving && composer.targetID == "p1")

        composer.debugKeys(up: false)
        let other = BarField(frame: CGRect(x: 33, y: 798, width: 280, height: 48))
        stage.window.insertSubview(other, belowSubview: composer.host)
        composer.present(for: "p2", in: stage.window, from: other)
        #expect(composer.targetID == "p2" && other.isLent && !stage.field.isLent)
    }

    /// Closed before its keys came (a page turned): the bar has its field.
    @Test func closedBeforeTheKeysItGivesTheFieldBack() {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        stage.composer.dismiss()
        #expect(!stage.composer.isPresented && !stage.field.isLent)
    }

    /// One glass (the owner, 2026-12-25): in the bar and on the keys, UIKit's
    /// own, as the bar's.
    @Test(arguments: [true, false])
    func itsGlassIsTheSameInTheBarAndOnTheKeys(overMedia: Bool) {
        let stage = Stage()
        defer { stage.window.isHidden = true }
        stage.composer.standsOverMedia = overMedia
        func isTheBars() -> Bool {
            guard let glass = stage.composer.bar.field.effect as? UIGlassEffect else { return false }
            return glass.tintColor == nil
        }
        stage.composer.present(for: "p1", in: stage.window, from: stage.field)
        #expect(isTheBars())
        stage.composer.debugKeys(up: true)
        #expect(isTheBars())
        stage.composer.debugKeys(up: false)
        #expect(isTheBars())
    }
}

/// The rule itself, at every frame (#3170): the field never under the keys,
/// and never a jump, however often they turn round.
struct KeysPathTests {
    /// The keys' share of the way, as UIKit's own spring draws them.
    @Test func theCurveIsTheKeyboards() {
        #expect(KeysPath.progress(-1, of: 0.38) == 0 && KeysPath.progress(0, of: 0.38) == 0)
        #expect(KeysPath.progress(0.38, of: 0.38) == 1 && KeysPath.progress(0, of: 0) == 1)
        // Read off the keyboard guide, iOS 27.2, 0.1 s in.
        #expect(abs(KeysPath.progress(0.1, of: 0.3833) - 0.682) < 0.01)
    }

    /// Turned round at any moment, up or down.
    @Test(arguments: [[], [0.05], [0.1], [0.2], [0.05, 0.1], [0.12, 0.2, 0.26], [0.02, 0.04, 0.06, 0.3]])
    func theFieldIsNeverUnderTheKeysNorJumps(turns: [Double]) {
        let slack: CGFloat = 20, keys: CGFloat = 347, duration = 0.3833
        var path = KeysPath(), up = true, last: CGFloat = slack
        let starts = [0] + turns
        for (index, start) in starts.enumerated() {
            path.move(to: up ? keys : 0, at: start, duration: duration)
            up.toggle()
            let end = index + 1 < starts.count ? starts[index + 1] : start + duration + 0.05
            for time in stride(from: start, through: end, by: 1.0 / 240) {
                let rise = path.rise(at: time), field = rise + path.lift(slack: slack, at: time)
                #expect(field >= rise - 0.001, "under the keys at \(time)")
                #expect(field >= slack - 0.001, "below its place in the bar at \(time)")
                #expect(rise < slack || abs(field - rise) < 0.001, "parted from the keys at \(time)")
                #expect(abs(field - last) < 14, "a jump of \(field - last) at \(time)")
                last = field
            }
        }
        #expect(abs(path.target - (up ? 0 : keys)) < 0.001)
    }

    /// At rest in the bar it stands exactly there, whenever the keys went: the
    /// clock's rounding kept it 0.4 pt lower until the bar took it back.
    @Test func itRestsExactlyInTheBar() {
        for start in stride(from: 2_149_000.1, to: 2_149_040, by: 0.137) {
            var path = KeysPath()
            path.move(to: 347, at: start - 2, duration: 0.3833)
            path.move(to: 0, at: start, duration: 0.3833)
            #expect(path.lifts(slack: 20, from: start).last == 20, "from \(start)")
        }
    }

    /// It lands when the keys pass it: before they are gone, and it is on them
    /// until then.
    @Test func itLandsWhenTheKeysPassIt() {
        var path = KeysPath()
        path.move(to: 347, at: 10, duration: 0.3833)
        path.move(to: 0, at: 11, duration: 0.3833)
        let landing = path.landing(slack: 20, from: 11)
        #expect(landing > 11.15 && landing < 11.3, "\(landing)")
        #expect(path.lift(slack: 20, at: landing - 0.01) == 0 && path.lift(slack: 20, at: landing + 0.01) > 0)
        #expect(path.landing(slack: 20, from: 12) == 12, "already there")
    }

    /// What is given to Core Animation says the same, from the bar's place
    /// to none.
    @Test func theLiftGoesOnceTheKeysReachTheField() throws {
        var path = KeysPath()
        path.move(to: 347, at: 10, duration: 0.3833)
        let up = path.lifts(slack: 20, from: 10)
        #expect(up.first == 20 && up.last == 0 && zip(up, up.dropFirst()).allSatisfy { $0 >= $1 })
        path.move(to: 0, at: 11, duration: 0.3833)
        let down = path.lifts(slack: 20, from: 11)
        let landed = try #require(down.last)
        #expect(down.first == 0 && abs(landed - 20) < 0.001)
        // The keys told the same height twice (the emote panel): nothing.
        var still = path
        still.move(to: 0, at: 12, duration: 0.3833)
        #expect(still.target == 0 && still.moves.count <= path.moves.count)
    }
}
