import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import PostGrid

/// THE LINE UNDER AN AUTHOR'S NAME (#3035): one mapping from where the
/// viewer stands with the author to one line — "👥 Friends", "Follows you",
/// "@handle" — shared by the media page's author line and the lists' band
/// (#3036); and the Follow beside it, worded per host, on glass over
/// media.
@MainActor
struct AuthorContextLineTests {
    // MARK: - The mapping

    /// The single most useful fact, in the issue's order: friends, then a
    /// follower, then the handle for everyone else — and while the relation
    /// is not known yet.
    @Test(arguments: [
        (FollowRelation?.some(.mutual), AuthorContextLine.friends),
        (.followedBy, .followsYou),
        (.notFollowing, .handle),
        (.following, .handle),
        (.requested, .handle),
        (.viewer, .handle),
        (.blocked, .handle),
        (nil, .handle),
    ])
    func eachRelationHasItsLine(_ relation: FollowRelation?, _ line: AuthorContextLine) {
        #expect(AuthorContextLine(relation: relation) == line)
    }

    @Test func theLinesWordsAndGlyph() {
        #expect(AuthorContextLine.friends.words(handle: "tessa") == "Friends")
        #expect(AuthorContextLine.friends.showsFriendsGlyph)
        #expect(AuthorContextLine.followsYou.words(handle: "noah") == "Follows you")
        #expect(!AuthorContextLine.followsYou.showsFriendsGlyph)
        #expect(AuthorContextLine.handle.words(handle: "rita.moreno") == "@rita.moreno")
        #expect(!AuthorContextLine.handle.showsFriendsGlyph)
        #expect(AuthorContextLine.handle.words(handle: "") == nil, "an orphaned @ for a post with no handle")
    }

    /// With an age after it, as the band draws it (#3036); without one, as
    /// the media page does; the age alone when there are no words.
    @Test(arguments: [
        (AuthorContextLine.friends, "2h" as String?, "Friends · 2h" as String?),
        (.followsYou, "3d", "Follows you · 3d"),
        (.handle, "5h", "@rita.moreno · 5h"),
        (.friends, nil, "Friends"),
        (.followsYou, nil, "Follows you"),
        (.handle, nil, "@rita.moreno"),
        (.handle, "", "@rita.moreno"),
    ])
    func theLineWithAndWithoutAnAge(_ line: AuthorContextLine, _ age: String?, _ text: String?) {
        #expect(line.text(handle: "rita.moreno", age: age) == text)
    }

    @Test func noHandleKeepsTheAgeAlone() {
        #expect(AuthorContextLine.handle.text(handle: "", age: "2h") == "2h")
        #expect(AuthorContextLine.handle.text(handle: "", age: nil) == nil)
        #expect(AuthorContextLine.followsYou.text(handle: "", age: "2h") == "Follows you · 2h")
    }

    /// VoiceOver reads the name and the line as one element.
    @Test func voiceOverReadsTheNameAndTheLine() {
        #expect(AuthorContextLine.followsYou.spokenIdentity(name: "Noah Brandt", handle: "noah") == "Noah Brandt, follows you")
        #expect(AuthorContextLine.friends.spokenIdentity(name: "Tessa Lima", handle: "tessa") == "Tessa Lima, friend")
        #expect(AuthorContextLine.handle.spokenIdentity(name: "Rita Moreno", handle: "rita.moreno") == "Rita Moreno, @rita.moreno")
        #expect(AuthorContextLine.followsYou.spokenIdentity(name: "Noah Brandt", handle: "noah", spokenAge: "3 days ago")
                == "Noah Brandt, follows you, 3 days ago")
    }

    // MARK: - The line's view

    private static func lineView(
        _ line: AuthorContextLine, handle: String = "rita.moreno", age: String? = nil, width: CGFloat = 300
    ) -> AuthorContextLineView {
        let view = AuthorContextLineView()
        view.configure(line: line, handle: handle, age: age)
        let height = view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).height
        view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        view.layoutIfNeeded()
        return view
    }

    @Test func theViewDrawsTheMappingsLine() {
        let friends = Self.lineView(.friends, age: "2h")
        #expect(friends.text == "Friends · 2h")
        #expect(friends.debugShowsGlyph, "a friend's line lost its two people")
        #expect(friends.debugAgeText == " · 2h")
        let follower = Self.lineView(.followsYou)
        #expect(follower.text == "Follows you")
        #expect(!follower.debugShowsGlyph)
        #expect(follower.debugAgeText == nil)
        let handle = Self.lineView(.handle, age: "5h")
        #expect(handle.text == "@rita.moreno · 5h")
        #expect(!handle.debugShowsGlyph)
    }

    /// THE AGE IS NEVER CUT: a long handle gives way first.
    @Test func aLongHandleGivesWayBeforeTheAge() {
        let long = "maximilian.alexander.von.hohenzollern.the.third"
        let view = Self.lineView(.handle, handle: long, age: "2h", width: 160)
        #expect(view.debugWordsAreTruncated, "the handle did not give way")
        #expect(!view.debugAgeIsTruncated, "the age was cut")
        #expect(view.text == "@\(long) · 2h")
    }

    /// Off screen, a change is drawn at once; on screen, it cross-fades —
    /// the old line fading out where it stood, never a cut.
    @Test func aChangeOnScreenCrossFades() {
        let off = Self.lineView(.handle)
        off.setLine(.followsYou, animated: true)
        #expect(off.text == "Follows you")
        #expect(!off.debugIsCrossFading, "a line off screen faded")

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let on = Self.lineView(.handle)
        window.addSubview(on)
        on.layoutIfNeeded()
        on.setLine(.followsYou, animated: true)
        #expect(on.text == "Follows you")
        #expect(on.debugIsCrossFading, "the late relation cut in")
        on.setLine(.friends, animated: false)
        #expect(!on.debugIsCrossFading, "a line drawn at once kept its fade")
        #expect(on.debugShowsGlyph)
    }

    // MARK: - Follow, worded per host

    /// "Follow back" is the offer's own words; a host whose line says
    /// "Follows you" says "Follow". Requested is the same everywhere.
    @Test func followBackIsWordedPerHost() {
        #expect(AuthorFollowOffer.followBack.buttonTitle == "Follow back", "the offer's title changed for everyone")
        #expect(AuthorFollowOffer.followBack.buttonTitle(.offer) == "Follow back")
        #expect(AuthorFollowOffer.followBack.buttonTitle(.follow) == "Follow")
        #expect(AuthorFollowOffer.follow.buttonTitle(.follow) == "Follow")
        #expect(AuthorFollowOffer.requested.buttonTitle(.follow) == "Requested")
        #expect(AuthorFollowOffer.following.buttonTitle(.follow) == nil)
    }

    @Test func theButtonSaysItsHostsWord() {
        let caption = AuthorFollowButton(size: .compact)
        caption.personName = "Noah Brandt"
        caption.show(.followBack, animated: false)
        #expect(caption.content.title == "Follow back", "the caption row lost its Follow back")
        #expect(caption.accessibilityLabel == "Follow Noah Brandt back")

        let line = AuthorFollowButton(wording: .follow)
        line.personName = "Noah Brandt"
        line.show(.followBack, animated: false)
        #expect(line.content.title == "Follow")
        #expect(line.accessibilityLabel == "Follow Noah Brandt")
    }

    // MARK: - Follow over media

    /// Dark glass, its words in the primary, no ground of its own over it.
    @Test func overMediaFollowStandsOnDarkGlassInThePrimary() {
        let button = AuthorFollowButton.overMedia(size: .row, wording: .follow)
        #expect(button.wearsGlass)
        #expect(button.currentGround == nil, "a fill drawn over the glass")
        #expect(button.inkColor == AuthorFollowButton.glassInk)
        #expect(AuthorFollowButton.glassInk == Palette.brandTextOnDark, "the words are not the primary's text on dark")
        #expect(!AuthorFollowButton(size: .row).wearsGlass, "the band's Follow lost its tinted ground")
        button.show(.requested, animated: false)
        #expect(button.content.title == "Requested")
        #expect(button.isSelected)
        #expect(button.currentGround == nil)
    }

    /// The glass is made once in a window, on the ground's rect, under the
    /// words.
    @Test func theGlassIsMadeInAWindowUnderTheWords() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let button = AuthorFollowButton.overMedia(size: .row, wording: .follow)
        let glass = try #require(button.subviews.first as? UIVisualEffectView)
        #expect(glass.effect == nil, "a glass made off screen")
        button.show(.follow, animated: false)
        window.addSubview(button)
        button.frame = CGRect(x: 20, y: 20, width: 90, height: 34)
        button.layoutIfNeeded()
        let effect = try #require(glass.effect as? UIGlassEffect)
        // Plain native glass, the sound record's (owner, 2026-12-19: the
        // dark, tinted one read "trop foncé").
        #expect(effect.tintColor == nil)
        #expect(glass.overrideUserInterfaceStyle == .unspecified)
        #expect(button.subviews.first === glass, "the glass is not under the words")
        #expect(glass.frame == button.groundRect)
    }

    // MARK: - The fold's beat

    /// What waits on the fold runs as "✓ Following" folds: at once when
    /// nothing confirms, at the fold otherwise, and at once when the
    /// confirmation gives way.
    @Test func workWaitsForTheFold() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        window.isHidden = false
        defer { window.isHidden = true }
        let button = AuthorFollowButton(wording: .follow)
        let host = UIStackView(arrangedSubviews: [button])
        let band = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        band.addSubview(host)
        window.addSubview(band)
        let clock = ManualLoadingClock()
        button.loadClock = clock.clock
        var ran = 0
        button.atFold { ran += 1 }
        #expect(ran == 1, "nothing confirmed, yet the work waited")

        button.show(.followBack, animated: false)
        band.layoutIfNeeded()
        button.show(.following, animated: true)
        #expect(button.isConfirming)
        button.atFold { ran += 1 }
        #expect(ran == 1, "the line changed before the fold")
        clock.advance(AuthorFollowButton.confirmationDuration + 0.1)
        #expect(ran == 2, "the line never changed at the fold")

        button.show(.follow, animated: false)
        button.show(.following, animated: true)
        button.atFold { ran += 1 }
        button.show(.requested, animated: true)
        #expect(ran == 3, "the work was lost when the confirmation gave way")
    }
}
