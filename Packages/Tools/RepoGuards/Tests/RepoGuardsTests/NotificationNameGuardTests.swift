import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#2376): the economy's and the storage scope's
/// changes are observed on the instance that changed, typed
/// (`StoreChanges`, `StakePackSelling.observeChanges`,
/// `LikeOutboxSender.onLikesGivenBack`), and the viewer's on the app's one
/// `ViewerEvents` (a viewer change, an active-profile switch) and
/// `UnavailablePosts.onChange` — never through a name posted on
/// `NotificationCenter.default`.
///
/// A raw name was heard by anyone, from any instance: an observer with
/// `object: nil` answered for every wallet in the process, parallel test
/// suites heard each other's posts, and the payload was an untyped
/// `userInfo`. The retired names below must not come back, neither as the
/// string a `Notification.Name` was made of nor as the Swift name it was
/// reached by — in sources or in tests, under `App/` and `Packages/`.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct NotificationNameGuardTests {
    /// The strings the retired `Notification.Name`s were made of.
    static let retiredRawNames: [String] = [
        "wallet.didChange",
        "wallet.stakeRefunded",
        "likeOutbox.didChange",
        "countries.unlocks.didChange",
        "profile.items.didChange",
        "stakePack.didChange",
        "LikeOutboxSender.likesGivenBack",
        "welcomeGift.didChange",
        "storageScope.didChange",
        "ViewerDidChange",
        "cn.wynn.core-platform-ios.activeProfileDidChange",
        "UnavailablePostsDidChange",
    ]

    /// The Swift names they were reached by.
    static let retiredSymbols: [String] = [
        "WalletStore.didChangeNotification",
        "WalletStore.stakeRefundedNotification",
        "LikeOutbox.didChangeNotification",
        "CountryUnlockStore.didChangeNotification",
        "ProfileItemStore.didChangeNotification",
        "stakePackDidChange",
        "LikeOutboxSender.likesGivenBack",
        "LikeOutboxSender.givenBackKey",
        "WelcomeGift.didChangeNotification",
        "StorageScope.didChangeNotification",
        "Notification.Name.viewerDidChange",
        "Notification.Name.activeProfileDidChange",
        "ActiveProfileChange",
        "UnavailablePosts.didChange",
        "UnavailablePosts.idsKey",
    ]

    /// The names reached as an implicit member (`forName: .viewerDidChange`,
    /// `observe(.viewerDidChange)`). Matched only as that — a leading dot
    /// after no identifier, and no call after it — since methods of the same
    /// name stay (`ViewerScoped.viewerDidChange(_:)`,
    /// `MainTabCoordinator.viewerDidChange(isMember:)`).
    static let retiredMembers: [String] = [
        "viewerDidChange",
        "activeProfileDidChange",
    ]

    /// `text` without its comments (line comments and doc comments), so a
    /// comment that tells the story of a retired name is not a use.
    static func code(_ text: String) -> String {
        ViewerStoreGuardTests.code(text)
    }

    /// The retired names `code` uses: a raw name as a string literal, a
    /// symbol as a whole word, or a member as an implicit member. One pass per
    /// kind, not one per name (#3152).
    static func retiredNames(in code: String) -> [String] {
        uses(rawPattern, in: code) + uses(symbolPattern, in: code) + uses(memberPattern, in: code).map { ".\($0)" }
    }

    private static let rawPattern = pattern(#""(?=("#, retiredRawNames, #")")"#)
    private static let symbolPattern = pattern(#"(?<!\w)(?=("#, retiredSymbols, #")(?!\w))"#)
    private static let memberPattern = pattern(#"(?<![\w)\]?!])\.(?=("#, retiredMembers, #")(?![\w(]))"#)

    private static func pattern(_ before: String, _ names: [String], _ after: String) -> NSRegularExpression {
        let names = names.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        // A fixed pattern: it compiles, or every run says so.
        // swiftlint:disable:next force_try
        return try! NSRegularExpression(pattern: before + names + after)
    }

    /// The names `regex` captures in `code`, each once.
    private static func uses(_ regex: NSRegularExpression, in code: String) -> [String] {
        Set(regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).compactMap { match in
            Range(match.range(at: 1), in: code).map { String(code[$0]) }
        }).sorted()
    }

    /// Every Swift file under `App/` and `Packages/`, tests included: its
    /// path from the repository root, and its code (comments dropped).
    static func files() -> [(path: String, code: String)] {
        var files: [(path: String, code: String)] = []
        let root = ViewerStoreGuardTests.root
        let rootPath = root.path + "/"
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: root.appendingPathComponent(folder)) {
                let path = url.path
                // This guard names every retired name, on purpose.
                guard url.pathExtension == "swift", !path.contains("/.build/"),
                      !path.hasSuffix("/NotificationNameGuardTests.swift"),
                      let text = try? RepoSources.text(of: url) else { continue }
                let relative = path.hasPrefix(rootPath) ? String(path.dropFirst(rootPath.count)) : path
                files.append((relative, code(text)))
            }
        }
        return files
    }

    @Test func theGuardReadsNamesAndSymbols() {
        let text = """
        static let didChangeNotification = Notification.Name("wallet.didChange")
        center.addObserver(forName: WalletStore.didChangeNotification, object: wallet, queue: nil) { _ in }
        NotificationCenter.default.post(name: .stakePackDidChange, object: nil)
        /// Was `WalletStore.didChangeNotification` ("wallet.didChange").
        let fine = Notification.Name("wallet.didChangeSomethingElse")
        let alsoFine = wallet.changes // WalletStore.didChangeNotification
        let notMine = MapFavoritesStore.didChangeNotification
        """
        let found = Self.retiredNames(in: Self.code(text))
        #expect(found.sorted() == ["WalletStore.didChangeNotification", "stakePackDidChange", "wallet.didChange"])
        #expect(Self.retiredNames(in: "let x = myStorageScope.didChangeNotificationCount").isEmpty)
    }

    /// The viewer's names (#2376, stage 4): the notification is gone, the
    /// methods of the same name stay.
    @Test func theGuardReadsTheViewerNamesAndLeavesTheMethods() {
        let text = """
        static let viewerDidChange = Notification.Name("ViewerDidChange")
        center.addObserver(forName: .activeProfileDidChange, object: nil, queue: .main) { _ in }
        tokens.observe(.viewerDidChange) { }
        let id = ActiveProfileChange.profileID(from: note)
        center.post(name: UnavailablePosts.didChange, object: self)
        await cache.viewerDidChange(state)
        tabCoordinator.viewerDidChange(isMember: true)
        self?.viewerDidChange()
        func viewerDidChange() {}
        events.onActiveProfileChange { _ in }
        events.publishActiveProfileChange(id)
        """
        let found = Self.retiredNames(in: Self.code(text))
        #expect(found.sorted() == [
            ".activeProfileDidChange", ".viewerDidChange", "ActiveProfileChange", "UnavailablePosts.didChange",
            "ViewerDidChange",
        ])
        #expect(Self.retiredNames(in: "await cache.viewerDidChange(state)\nself.viewerDidChange()").isEmpty)
    }

    @Test func noRetiredNotificationNameComesBack() {
        let files = Self.files()
        // The guard sees the files it was written against.
        #expect(files.contains { $0.path.hasSuffix("CoreStorage/StoreChanges.swift") })
        #expect(files.contains { $0.path.hasSuffix("CoreModels/ViewerEvents.swift") })

        let found = files.flatMap { file in
            Self.retiredNames(in: file.code).map { "\(file.path): \($0)" }
        }
        #expect(
            found.isEmpty,
            "A retired notification name is back — observe the instance's typed changes (or ViewerEvents) instead: \(found)"
        )
    }
}
