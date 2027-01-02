import Foundation
import RepoGuards
import Testing

/// THE BAR CONTRACT'S GUARD (#1679, `dev/BAR_CONTRACT.md`): no new screen
/// may build a bar item the old way. Scans the app and every package for the
/// shapes the contract retires, against a baseline of what is still to be
/// converted — a file may only go DOWN.
///
/// - A custom-view item (`UIBarButtonItem(customView:`) is made only by
///   `BarItems` (`stretched`, `container`): an icon is `BarItems.icon`, a
///   wide word `BarItems.stretched`, a complex container
///   `BarItems.container` — all with an identifier.
/// - `hidesSharedBackground = true` (a button drawing a glass of its own in
///   the bar) is the old wide pattern (R5).
/// - `SnapNavControls.make…` builds icon `UIButton`s for bars (R1).
/// - `morphNavigationBar(` cross-dissolves a bar by hand (R3).
/// - A glyph set on an item without `BarItems.glyph(…)` is not centred for
///   the eye (R1, #3165).
/// - A screen is left by a ✕, never by a bar item that says "Cancel" (R8,
///   #3271).
/// - A bar kept by `BarItemStore` (#2331) is handed its items only through
///   the store, which keeps what stays and skips an unchanged list.
///
/// ⚠️ A FAILURE HERE IS EITHER A NEW VIOLATION — build the item through
/// `BarItems` — OR A FILE THAT GOT BETTER: lower its count below (or remove
/// it) in the same change, so the baseline keeps shrinking to nothing.
struct BarContractGuardTests {
    /// Files still holding custom-view items made by hand, and how many.
    static let customViewDebt: [String: Int] = [:]

    /// Files whose bar buttons still draw their own glass.
    static let ownGlassDebt: [String: Int] = [:]

    /// Files still building icon buttons for bars through `SnapNavControls`.
    static let iconButtonDebt: [String: Int] = [:]

    /// Files still cross-dissolving a bar by hand.
    /// None: the inbox and relationships searches moved to
    /// `UISearchController`, and the dissolve helper is deleted (#1679).
    static let barMorphDebt: [String: Int] = [:]

    /// The only screens that hang a selector in the tab bar's accessory
    /// (#2337, the owner 2026-11-12): the DEBUG lens bench alone. The paged
    /// TAB ROOTS wear theirs in the navigation bar, right of the bell
    /// (`BarSelectorItem`; Messages' Chats | Requests | Suggestions), and the
    /// profile's is in its header, then in its bar (#2475). Not a debt to pay
    /// down: a new screen putting its selector in the band fails here.
    static let selectorAccessoryHosts: [String: Int] = [
        "Packages/Core/DebugTools/Sources/DebugTools/LensLab.swift": 1,
    ]

    /// The only bar item that says "Cancel" (R8, #3271): in Search's Filters it
    /// puts the old filters back, which a ✕ would not say. Not a debt.
    static let cancelWordHosts: [String: Int] = [
        "Packages/Features/Search/Sources/Search/Views/SearchFilterSheetViewController.swift": 1,
    ]

    /// Hosts whose bars are kept by identifier (`BarItemStore`, #2331): an
    /// item that stays keeps its instance, a state change is made in place,
    /// and the bar is handed a group only when its list changes. A host
    /// converted joins this list; a direct write here would hand the bar
    /// items behind the store's back.
    static let keptBarHosts: Set<String> = [
        "Packages/Features/Notifications/Sources/Notifications/Views/NotificationsViewController+Mute.swift",
        // The notifications' corner: Select / Done, Clear All / Clear (n) (#2730).
        "Packages/Features/Notifications/Sources/Notifications/Views/NotificationsViewController+Select.swift",
        // The profile page's bar (#2531), and the conversation info page's.
        "Packages/Features/Profile/Sources/Profile/Views/ProfileNavigationBarComposer.swift",
        // Someone else's toolbar on their profile (#2475).
        "Packages/Features/Profile/Sources/Profile/Views/ProfileRelationToolbar.swift",
        "Packages/Features/Chat/Sources/Chat/Info/ConversationInfoPageViewController.swift",
        // The sound sheet's, and its pushed sections' (#3164).
        "Packages/Features/Feed/Sources/Feed/Snap/Sound/SoundSheetViewController+Toolbar.swift",
    ]

    /// Where custom-view items are MADE: the contract's own factory.
    static let factory = "Packages/Core/DesignSystem/Sources/DesignSystem/Components/BarItems.swift"

    @Test func noNewCustomViewBarItem() throws {
        try expectWithinDebt(#"UIBarButtonItem\(customView:"#, debt: Self.customViewDebt, exempt: [Self.factory])
    }

    @Test func noNewBarButtonDrawingItsOwnGlass() throws {
        // The factory's `container(…, ownBackground:)` is the one place it is
        // set — for a control that draws its own capsule (R6).
        try expectWithinDebt(#"hidesSharedBackground\s*=\s*true"#, debt: Self.ownGlassDebt, exempt: [Self.factory])
    }

    /// A glyph alone in a bar's bubble is centred for the eye (#3165): it goes
    /// through `BarItems.icon` or `BarItems.glyph`. One set without them
    /// stands half a point lower than its neighbours, and jumps when a
    /// screen that does it right replaces it.
    @Test func everyBarGlyphIsCentredThroughTheFactory() throws {
        // Past what is fine as it is: no image, the factory's own argument, a
        // system symbol, and the two bitmaps drawn on their image's centre.
        let fine = #"(nil\b|image\b|(BarItems\.)?glyph\(|Self\.image\(|RedoGlyph\.|UIImage\.symbol\(named: "(?!core\.))"#
        try expectWithinDebt(
            #"UIBarButtonItem\((\s*title:[^,()]*,)?\s*image:(?!\s*"# + fine + #")(?!\))"#, debt: [:]
        )
        try expectWithinDebt(
            #"[iI]tem\??\.image = (?!"# + fine + #")[^\n]*(AppSymbol|UIImage\.symbol|SaveStar)"#, debt: [:]
        )
    }

    @Test func noNewIconButtonForABar() throws {
        try expectWithinDebt(#"SnapNavControls\.make"#, debt: Self.iconButtonDebt)
    }

    @Test func noNewHandMadeBarMorph() throws {
        try expectWithinDebt(#"morphNavigationBar\("#, debt: Self.barMorphDebt)
    }

    /// The paged tab roots' selector is in the navigation bar (#2337), the
    /// profile's in its header (#2475): no new `SelectorAccessory`.
    @Test func theSelectorAccessoryStaysTheProfiles() throws {
        try expectWithinDebt(#"SelectorAccessory\(strip:"#, debt: Self.selectorAccessoryHosts)
    }

    /// An item made, or retitled, with the word "Cancel".
    private static let cancelWord = #"(BarItems\.\w+|UIBarButtonItem)\(\s*(id:\s*[^,()]+,\s*)?title:\s*"Cancel""#
        + #"|[iI]tem\??\.title\s*=\s*"Cancel""#

    @Test func aScreenIsLeftByACrossNotByTheWordCancel() throws {
        try expectWithinDebt(
            Self.cancelWord, debt: Self.cancelWordHosts,
            fix: "BarItems.icon with AppSymbol.closeMark, its label \"Cancel\" (R8)"
        )
    }

    @Test func theWordCancelIsSeenHoweverTheItemIsMade() throws {
        let word = try Regex(Self.cancelWord)
        for refused in [
            #"BarItems.title(id: ItemID.cancel, title: "Cancel") { }"#,
            #"BarItems.title(id: "a.cancel", title: "Cancel", prominent: true) { }"#,
            "UIBarButtonItem(\n    title: \"Cancel\",\n    style: .plain)",
            #"cancelItem.title = "Cancel""#,
        ] {
            #expect(refused.contains(word), "\(refused)")
        }
        for fine in [
            #"BarItems.icon(id: "a.cancel", image: cross, label: "Cancel") { }"#,
            #"UIAlertAction(title: "Cancel", style: .cancel)"#,
        ] {
            #expect(!fine.contains(word), "\(fine)")
        }
    }

    @Test func aKeptBarIsHandedItsItemsOnlyThroughItsStore() throws {
        let write = try Regex(
            #"set(ToolbarItems|LeftBarButtonItems|RightBarButtonItems|OwnTrailingBarItems)\(|\b(toolbarItems|leftBarButtonItems|rightBarButtonItems)\s*=(?!=)"#
        )
        var problems: [String] = []
        for path in Self.keptBarHosts.sorted() {
            let url = Self.root.appendingPathComponent(path)
            let text = try RepoSources.text(of: url)
            // The store may be declared in the host's main file (an
            // extension can't hold stored properties); what this file must
            // do is hand its bar over through one.
            #expect(text.range(of: #"Store\.apply\("#, options: .regularExpression) != nil,
                    "\(path) no longer hands its bar over through a BarItemStore")
            let code = text.split(separator: "\n").filter {
                !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
            }
            for line in code where line.contains(write) {
                problems.append("\(path): \(line.trimmingCharacters(in: .whitespaces)) — apply it through the store")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    // MARK: - The scan

    /// The repository's root.
    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // DesignSystemTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // DesignSystem
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
            .resolvingSymlinksInPath()
    }

    private func expectWithinDebt(
        _ pattern: String, debt: [String: Int], exempt: Set<String> = [],
        fix: String = "build the item through BarItems"
    ) throws {
        let regex = try Regex(pattern)
        let found = try Self.counts(of: regex).filter { !exempt.contains($0.key) }
        var problems: [String] = []
        for (path, count) in found.sorted(by: { $0.key < $1.key }) {
            let allowed = debt[path] ?? 0
            if count > allowed {
                problems.append("\(path): \(count) (allowed \(allowed)) — \(fix)")
            } else if count < allowed {
                problems.append("\(path): \(count), baseline \(allowed) — lower the baseline")
            }
        }
        for (path, allowed) in debt where found[path] == nil {
            problems.append("\(path): 0, baseline \(allowed) — remove it from the baseline")
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// Every Swift source under `App/` and `Packages/` (tests left out), by
    /// repository-relative path, with how often `regex` occurs in it.
    private static func counts(of regex: Regex<AnyRegexOutput>) throws -> [String: Int] {
        let root = Self.root
        var result: [String: Int] = [:]
        for folder in ["App", "Packages"] {
            let base = root.appendingPathComponent(folder)
            guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else {
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let path = url.resolvingSymlinksInPath().path
                guard !path.contains("/Tests/"), !path.contains("/.build/") else { continue }
                let text = try RepoSources.text(of: url)
                let count = text.matches(of: regex).count
                guard count > 0 else { continue }
                guard path.hasPrefix(root.path + "/") else { continue }
                let relative = String(path.dropFirst(root.path.count + 1))
                result[relative] = count
            }
        }
        return result
    }
}
