import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#1144): every pushed screen states how it is left —
/// it is a `StackScreen` (DesignSystem), or it inherits from one.
///
/// Whether a class is ever PUSHED cannot be read from its source: push sites
/// take values built elsewhere, and several classes are both a child page and
/// a pushed screen. So every view controller class under `App/` and
/// `Packages/` (tests excluded) declares its contract, or is named below with
/// the reason it is never pushed. A new screen fails here until it says one
/// or the other, and the failure lists it.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct StackScreenGuardTests {
    /// Class name → why it is never pushed.
    static let neverPushed: [String: String] = [
        // A tab's or the drawer's root.
        "MapsViewController": "Home's root (the map)",
        "MessagesInboxViewController": "Messages' root",
        "GuestSignInViewController": "Messages' root for a guest",
        "NotificationsViewController": "the drawer's root",
        // A child page or a container, never on a stack of its own.
        "ConversationListViewController": "a page of the inbox",
        "SuggestionsViewController": "a page of the inbox",
        "InboxSearchResultsViewController": "the inbox search's results controller",
        "SearchPeoplePage": "a page of search results",
        "SearchPendingSurfaceViewController": "a page of search results",
        "PostSetSurfaceViewController": "a page of search results and hashtags",
        "ProfileRelationshipListViewController": "a page of the relationship lists",
        "PersonListPageViewController": "a page of the lists behind a hero header's counters (#2237)",
        "PostDetailViewController": "the feed's side panel",
        "SideDrawerContainerViewController": "the drawer's container",
        "LeavingScreenSafetyNet": "an invisible child the leaving-screen lock adds to a screen, never shown (#3042)",
        "ReactionPageWatch": "an invisible child of the page the reaction rail opens from (#3215)",
        "LensLabPage": "a page of the DEBUG lens bench",
        "VoiceLabViewController": "the DEBUG voice bench's root, alone in the window (#2101)",
        "TopFadeLabViewController": "the DEBUG top-fade bench's root, alone in the window (#2286)",
        "LatencyBenchViewController": "the DEBUG latency bench (#2116): a bare UIKit screen on purpose, it measures UIKit's own floor",
        "DebugListViewController": "the DEBUG dashboard's own stack (#2131), in its own window, never on the app's",
        "DebugLogViewController": "the DEBUG dashboard's log viewer (#2132), in its own window, never on the app's",
        "DebugTextViewController": "the DEBUG dashboard's text viewer (#2133), in its own window, never on the app's",
        "DebugReportViewController": "the DEBUG dashboard's bug report (#2134), in its own window, never on the app's",
        // A sheet's or a modal's root: left by its own close or swipe-down.
        "WalletSheetViewController": "a sheet",
        "ToastMessageSheet": "a sheet",
        "CountryUnlockSheetViewController": "a sheet",
        "PostPlaceSheetViewController": "a sheet",
        "SoundSheetViewController": "a sheet",
        "CaptureSoundStartViewController": "a sheet",
        "SearchFilterSheetViewController": "a sheet",
        "AppealComposerViewController": "a sheet",
        "EditPostViewController": "a sheet",
        "TextPostComposerViewController": "a sheet",
        "OverSheetFeedHost": "a sheet",
        "ShareSheetViewController": "a sheet",
        "ProfileSwitcherMenuController": "a menu over the screen, left by a pick or a tap outside",
        "ThreadPhotoViewerController": "a full-screen viewer",
        "MediaStickerPickerViewController": "a sheet",
        "PostPreviewViewController": "a context menu's preview",
        "AppLockViewController": "a full-screen cover",
        "ScreenTimeReminderViewController": "a sheet",
        "LaunchViewController": "the window's launch root",
        "SignInSheetContainer": "a sheet",
        "CaptureViewController": "the camera's root",
        "HapticPlaygroundViewController": "a DEBUG sheet",
        "VoiceCatalogViewController": "a DEBUG sheet, and the root of -voice-catalog (#2205)",
        "EmbedCatalogViewController": "a DEBUG sheet, and the root of -embed-catalog (#2216)",
        "AppButtonCatalogViewController": "a DEBUG sheet",
        "IconLabViewController": "a DEBUG sheet, the dashboard's Icon lab (#2877)",
        "SnapCommentsSheetViewController": "a sheet",
        "ReactionPopover": "a popover: the reaction rail's bubble (#3216)",
        "ConversationEditViewController": "a sheet: a group's or a channel's editing sheet (#2237)",
        "PassThroughRootController": "the root of a window over the app's: the toasts', the debug button's",
        // Neither.
        "StatusBarAnswerer": "nobody's child: it answers for the status bar's ink alone (#3154)",
        "HeroPageViewController": "a base class: its subclasses state theirs",
    ]

    /// A view controller class declaration: its name, then its superclass.
    static let declaration = try! NSRegularExpression(
        pattern: #"^\s*(?:@\w+\s+)*(?:(?:public|package|open|final|internal|fileprivate|private)\s+)*class\s+(\w+)\s*(?:<[^>]*>)?\s*:\s*([\w.]+)"#,
        options: .anchorsMatchLines
    )

    /// Whether a superclass makes the class a view controller (navigation
    /// controllers excluded: they hold screens).
    static func isScreen(superclass: String) -> Bool {
        superclass.hasSuffix("ViewController") && !superclass.hasSuffix("NavigationController")
    }

    /// Classes in `text`, by name → superclass, screens only.
    static func screens(in text: String) -> [String: String] {
        let range = NSRange(text.startIndex..., in: text)
        var found: [String: String] = [:]
        for match in declaration.matches(in: text, range: range) {
            guard let name = Range(match.range(at: 1), in: text), let parent = Range(match.range(at: 2), in: text)
            else { continue }
            let superclass = String(text[parent])
            if isScreen(superclass: superclass) { found[String(text[name])] = superclass }
        }
        return found
    }

    /// Whether `text` makes `name` a `StackScreen`, in its declaration or an
    /// extension.
    static func declaresContract(_ name: String, in text: String) -> Bool {
        contractHolders(in: text).contains(name)
    }

    /// Every type a class or an extension declares `StackScreen` for, in one
    /// pass. Asking per screen ran a `[^{]*` pattern over the whole repository
    /// once per screen: four minutes of this lane (#2371).
    static func contractHolders(in text: String) -> Set<String> {
        let pattern = try! NSRegularExpression(pattern: #"(?:extension|class)\s+(\w+)\b[^{]*:\s*[^{]*\bStackScreen\b"#)
        let range = NSRange(text.startIndex..., in: text)
        return Set(pattern.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        })
    }

    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CoreNavigationTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // CoreNavigation
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
    }

    /// Every source file's text, tests excluded (`ScreenGroundGuardTests` reads it too).
    static func sources() -> String {
        var texts: [String] = []
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: root.appendingPathComponent(folder)) {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/Tests/"), !path.contains("/.build/"),
                      let text = try? RepoSources.text(of: url) else { continue }
                texts.append(text)
            }
        }
        return texts.joined(separator: "\n")
    }

    @Test func theGuardReadsDeclarationsAndContracts() {
        let text = """
        final class AScreen: UIViewController {}
        public final class AStep<Tab: Equatable>: AuthStepTableViewController {}
        package final class APackageScreen: UIViewController {}
        final class AStack: UINavigationController {}
        extension AScreen: StackScreen {
        """
        // `package` too (#2382): the settings screens are package-visible.
        #expect(Self.screens(in: text) == [
            "AScreen": "UIViewController", "AStep": "AuthStepTableViewController",
            "APackageScreen": "UIViewController",
        ])
        #expect(Self.declaresContract("AScreen", in: text))
        #expect(!Self.declaresContract("AStep", in: text))
        #expect(Self.declaresContract("B", in: "final class B: UIViewController, StackScreen {"))
    }

    @Test func everyScreenStatesHowItIsLeft() {
        let text = Self.sources()
        let screens = Self.screens(in: text)
        #expect(screens.count > 100, "found \(screens.count) screens: the scan is broken")
        let holders = Self.contractHolders(in: text)
        var memo: [String: Bool] = [:]
        func states(_ name: String) -> Bool {
            if let known = memo[name] { return known }
            memo[name] = false
            let answer = holders.contains(name) || screens[name].map(states) == true
            memo[name] = answer
            return answer
        }
        let missing = screens.keys.filter { !states($0) && Self.neverPushed[$0] == nil }.sorted()
        #expect(missing.isEmpty, "screens with no contract — declare `StackScreen` (how they are left) or name them in `neverPushed` with the reason: \(missing)")
        let stale = Self.neverPushed.keys.filter { screens[$0] == nil || states($0) }.sorted()
        #expect(stale.isEmpty, "`neverPushed` names classes that are gone or state a contract: \(stale)")
    }
}
