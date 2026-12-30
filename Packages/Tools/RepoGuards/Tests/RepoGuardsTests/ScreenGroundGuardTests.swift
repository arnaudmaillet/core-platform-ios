import Foundation
import Testing

/// ⚠️ A REPO-WIDE GUARD (#2901): every screen states what it stands on — it
/// is a `GroundedScreen` (DesignSystem), `.content` or `.media`, or it
/// inherits from one.
///
/// A ground set high in the hierarchy and lifted back to black screen by
/// screen lets a media screen someone forgets, or one added later, turn grey
/// unseen (the owner, 2026-12-13). So every view controller class under
/// `App/` and `Packages/` (tests excluded) declares its ground, or is named
/// below with the reason it stands on none of its own: a sheet wears the
/// sheet ground (`Surface.sheet`), a page stands on its container's. A new
/// screen fails here until it says one or the other, and the failure lists
/// it. The screens are read as `StackScreenGuardTests` reads them.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct ScreenGroundGuardTests {
    /// Class name → why it declares no ground.
    static let withoutGround: [String: String] = [
        // A page or a container: it stands on the screen that holds it.
        "ConversationListViewController": "a page of the inbox",
        "SuggestionsViewController": "a page of the inbox",
        "InboxSearchResultsViewController": "the inbox search's results controller",
        "SearchPeoplePage": "a page of search results",
        "SearchPendingSurfaceViewController": "a page of search results",
        "PostSetSurfaceViewController": "a page of search results and hashtags",
        "ProfileRelationshipListViewController": "a page of the relationship lists",
        "PersonListPageViewController": "a page of the lists behind a hero header's counters",
        "PostDetailViewController": "the feed's side panel",
        "SideDrawerContainerViewController": "the drawer's container: its stack's screens declare theirs",
        "LeavingScreenSafetyNet": "an invisible child of the screen it locks (#3042): it draws nothing",
        "ReactionPageWatch": "an invisible child of the page the reaction rail opens from (#3215): it draws nothing",
        "StatusBarAnswerer": "nobody's child, it answers for the status bar's ink alone (#3154): it draws nothing",
        "HeroPageViewController": "a base class: its subclasses state theirs",
        // A sheet, a menu or a preview: the presentation gives it the sheet
        // ground, one step above the page (`Surface.sheet`).
        "WalletSheetViewController": "a sheet",
        "ToastMessageSheet": "a sheet",
        "EditPostViewController": "a sheet",
        "CountryUnlockSheetViewController": "a sheet",
        "PostPlaceSheetViewController": "a sheet",
        "SoundSheetViewController": "a sheet",
        "SearchFilterSheetViewController": "a sheet",
        "AppealComposerViewController": "a sheet",
        "TextPostComposerViewController": "a sheet",
        "ShareSheetViewController": "a sheet",
        "MediaStickerPickerViewController": "a sheet",
        "CaptureSoundStartViewController": "a sheet",
        "SnapCommentsSheetViewController": "a sheet",
        "ConversationEditViewController": "a sheet",
        "SignInSheetContainer": "a sheet",
        "OverSheetFeedHost": "a clear host over a sheet: the reader it pushes declares its own",
        "ProfileSwitcherMenuController": "a menu over the screen",
        "ReactionPopover": "a popover: the reaction rail's bubble, on iOS's own glass (#3216)",
        "PostPreviewViewController": "a context menu's preview",
        "PassThroughRootController": "the root of a window over the app's (the toasts', the debug button's): no ground",
        // DEBUG only: benches and catalogues, in their own window or sheet.
        "LensLabPage": "a page of the DEBUG lens bench",
        "VoiceLabViewController": "the DEBUG voice bench, alone in the window",
        "TopFadeLabViewController": "the DEBUG top-fade bench, alone in the window",
        "LatencyBenchViewController": "the DEBUG latency bench: UIKit's own floor, on purpose",
        "DebugListViewController": "the DEBUG dashboard, in its own window",
        "DebugLogViewController": "the DEBUG dashboard, in its own window",
        "DebugTextViewController": "the DEBUG dashboard, in its own window",
        "DebugReportViewController": "the DEBUG dashboard, in its own window",
        "HapticPlaygroundViewController": "a DEBUG sheet",
        "VoiceCatalogViewController": "a DEBUG sheet",
        "EmbedCatalogViewController": "a DEBUG sheet",
        "AppButtonCatalogViewController": "a DEBUG sheet",
        "IconLabViewController": "a DEBUG sheet",
    ]

    /// Every type a class or an extension declares `GroundedScreen` for, in
    /// one pass, comments stripped (a comment naming the protocol is no
    /// declaration).
    static func groundHolders(in text: String) throws -> Set<String> {
        let code = text.replacingOccurrences(of: #"//[^\n]*"#, with: "", options: .regularExpression)
        let pattern = try NSRegularExpression(pattern: #"(?:extension|class)\s+(\w+)\b[^{]*:\s*[^{]*\bGroundedScreen\b"#)
        let range = NSRange(code.startIndex..., in: code)
        return Set(pattern.matches(in: code, range: range).compactMap { match in
            Range(match.range(at: 1), in: code).map { String(code[$0]) }
        })
    }

    @Test func theGuardReadsGroundDeclarations() throws {
        let text = """
        extension AScreen: GroundedScreen { var ground: ScreenGround { .content } }
        final class BScreen: UIViewController, StackScreen, GroundedScreen {
        // extension CScreen: GroundedScreen {
        """
        #expect(try Self.groundHolders(in: text) == ["AScreen", "BScreen"])
    }

    @Test func everyScreenStatesWhatItStandsOn() throws {
        let text = StackScreenGuardTests.sources()
        let screens = StackScreenGuardTests.screens(in: text)
        #expect(screens.count > 100, "found \(screens.count) screens: the scan is broken")
        let holders = try Self.groundHolders(in: text)
        var memo: [String: Bool] = [:]
        func states(_ name: String) -> Bool {
            if let known = memo[name] { return known }
            memo[name] = false
            let answer = holders.contains(name) || screens[name].map(states) == true
            memo[name] = answer
            return answer
        }
        let missing = screens.keys.filter { !states($0) && Self.withoutGround[$0] == nil }.sorted()
        #expect(missing.isEmpty, "screens with no ground — declare `GroundedScreen` (`.content` or `.media`) or name them in `withoutGround` with the reason: \(missing)")
        let stale = Self.withoutGround.keys.filter { screens[$0] == nil || states($0) }.sorted()
        #expect(stale.isEmpty, "`withoutGround` names classes that are gone or declare a ground: \(stale)")
    }
}
