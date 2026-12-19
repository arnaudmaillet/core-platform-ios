import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import MediaUI

/// THE LINE'S ONE DRAWING (#3035, moved to MediaUI by #3041): the glyph, the
/// words and the age, the age never cut, a change cross-faded on screen —
/// for the media page's author line, the lists' band and the person pill.
@MainActor
struct AuthorContextLineViewTests {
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
}
