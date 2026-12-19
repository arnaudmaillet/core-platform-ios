import Testing
import UIKit
@testable import DesignSystem

/// Outline and fill by role (#2777): a control's outline at rest and fill
/// when on; a mark's, a glyph's over media and a primary button's fill.
@MainActor
struct SymbolRoleTests {
    @Test func eachGlyphPairsItsOutlineAndItsFill() {
        #expect(AppSymbol.like.filled == .liked && AppSymbol.liked.outline == .like)
        #expect(AppSymbol.save.filled == .saved && AppSymbol.saved.outline == .save)
        #expect(AppSymbol.comment.filled == .commentFilled)
        #expect(AppSymbol.bell.filled == .bellFill && AppSymbol.bellSlashFill.outline == .bellSlash)
        #expect(AppSymbol.friendsFill.outline == .friends && AppSymbol.megaphone.filled == .megaphoneFill)
        // Drawn one way only: their own pair.
        #expect(AppSymbol.play.outline == .play && AppSymbol.play.filled == .play)
        #expect(AppSymbol.bellBadge.filled == .bellBadge && AppSymbol.login.filled == .loginFill)
        // A pair's two halves point at each other.
        for symbol in AppSymbol.allCases {
            #expect(symbol.outline.filled == symbol.filled, "\(symbol)")
            #expect(symbol.filled.outline == symbol.outline, "\(symbol)")
            #expect(symbol.isFill == symbol.rawValue.hasSuffix(".fill"))
        }
    }

    @Test func aControlFillsOnlyWhenOn() {
        #expect(AppSymbol.liked.shape(role: .control) == .like, "at rest: outline, whichever half is named")
        #expect(AppSymbol.like.shape(role: .control, isOn: true) == .liked)
        #expect(AppSymbol.bell.shape(role: .control, isOn: false) == .bell)
    }

    /// The emote is a control like any other (#3034, the owner 2026-12-19,
    /// reversing #2894's "always filled"): its buttons and tabs draw the
    /// outline at rest, whichever half is named, and the fill only when on.
    /// No glyph is filled at rest as a control any more.
    @Test func theEmotesControlFaceIsTheOutline() {
        #expect(AppSymbol.emote.shape(role: .control) == .emote)
        #expect(AppSymbol.emoteFill.shape(role: .control) == .emote)
        #expect(AppSymbol.emote.name(role: .control) == "core.emote")
        #expect(AppSymbol.emote.shape(role: .control, isOn: true) == .emoteFill)
        for symbol in AppSymbol.allCases {
            #expect(symbol.shape(role: .control) == symbol.outline, "\(symbol)")
        }
    }

    @Test func everyOtherRoleFills() {
        for role in [SymbolRole.mark, .overMedia, .primary] {
            #expect(AppSymbol.like.shape(role: role) == .liked, "\(role)")
            #expect(AppSymbol.like.shape(role: role, isOn: true) == .liked, "\(role): the state is the colour's")
            #expect(AppSymbol.friends.shape(role: role) == .friendsFill)
        }
        #expect(AppSymbol.sendMessage.name(role: .primary) == "core.send.message.fill")
    }

    /// Over media the heart and the star fill at rest, in the ink (a
    /// template); the stake's pink and the saved gold still say the state.
    @Test func overMediaTheHeartAndTheStarFillAtRest() {
        let config = UIImage.SymbolConfiguration(pointSize: 17)
        let restingHeart = LikesSymbol.likeImage(staked: false, overMedia: true, config)
        #expect(restingHeart?.renderingMode == .alwaysTemplate, "in the column's ink")
        #expect(restingHeart?.pngData() == UIImage.symbol(named: LikesSymbol.glyph, configuration: config)?
            .withRenderingMode(.alwaysTemplate).pngData(), "the fill")
        #expect(LikesSymbol.likeImage(staked: false, config)?.pngData() != restingHeart?.pngData(), "chrome: outline")
        #expect(LikesSymbol.likeImage(staked: true, overMedia: true, config)?.renderingMode == .alwaysOriginal)
        let restingStar = SaveStar.image(saved: false, overMedia: true, config)
        #expect(restingStar?.renderingMode == .alwaysTemplate)
        #expect(restingStar?.pngData() == UIImage.symbol(named: SaveStar.glyph, configuration: config)?
            .withRenderingMode(.alwaysTemplate).pngData())
        #expect(SaveStar.image(saved: true, overMedia: true, config)?.renderingMode == .alwaysOriginal, "gold")
    }

    @Test func everyRoleDraws() {
        for symbol in AppSymbol.allCases {
            for role in [SymbolRole.control, .mark, .overMedia, .primary] {
                #expect(symbol.image(role: role) != nil, "\(symbol) as \(role)")
            }
        }
    }
}
