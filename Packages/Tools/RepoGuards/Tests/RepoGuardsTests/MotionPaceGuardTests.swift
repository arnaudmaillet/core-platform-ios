import Foundation
import RepoGuards
import Testing

/// ⚠️ ONE PACE FOR THE APP'S OWN ANIMATIONS (#3140): how long a thing takes to
/// come, to go or to answer a touch is its ROLE's, read from DesignSystem's
/// `MotionPace` — never a number typed at the call site. Two things that do
/// the same job then move at one speed, and a change of pace is one edit.
///
/// It scans every source file under `App/` and `Packages/` (tests, comments,
/// mocks and debug tools excluded) for lines that type an animation's
/// duration:
/// - **in the call** (`withDuration: 0.3`, `springDuration: 0.4`,
///   `.easeOut(duration: 0.2)`, `spring: 0.42`, a `? :` between two);
/// - **on an animation** (`fade.duration = 0.25`);
/// - **in a constant or a computed value one of those calls names**
///   (`static let settle: TimeInterval = 0.25`, then `withDuration: Self.settle`,
///   `Metrics.settle` or `BandPop.duration`).
///
/// ⚠️ THE LINES TYPED BEFORE THE CONTRACT ARE IN `baseline`, by file, and a
/// file's number may only go down. A failure here is either A NEW DURATION —
/// name a role: `MotionPace.duration(of: .element, .arriving)`, or its
/// `springDuration` — or A FILE THAT TYPES FEWER: lower its number (or remove
/// it at 0) in the same change.
///
/// Motion with a character of its own is not the contract's: `ownMotion` says
/// which, and why. So is what follows the keyboard: it keeps UIKit's duration,
/// and the fallback for a missing one is not counted.
///
/// ⚠️ WHAT IT CANNOT SEE: a duration handed on under another label, or built
/// from numbers with no decimal point. It holds the habit, not a proof.
struct MotionPaceGuardTests {
    /// The contract, and the way in whose curve needs a number of its own.
    static let contracts = ["Foundation/MotionPace.swift", "Transitions/HeroTiming.swift"]

    /// Path fragment → why its motion is its own (the issue's "what stays out").
    static let ownMotion: [String: String] = [
        "Components/StakeReceipt.swift": "a stake's receipt: an effect",
        "Components/Loader/": "the loader's cycle",
        "Components/PullRingGlyphView.swift": "pull to refresh",
        "Components/SkeletonBoneView.swift": "the skeletons' sweep, a loop",
        "EmoteKit/EmoteSkeleton.swift": "how an emote comes in",
        "ThreadKit/RecordSpin.swift": "a record turning, a loop",
        "Snap/SnapSubtitleView.swift": "follows the clip's clock",
        "Maps/Canvas/": "the map's camera and faces",
        "Maps/ViewModels/MapSelectionFollower.swift": "the map's camera",
    ]

    /// Not the app's own interface: mocks, tools and catalogues.
    static let outside = [
        "/Tests/", "/Generated/", "CoreNetworkingMocks", "/DebugTools/", "/DebugDashboard/", "/Instrumentation/", "/Debug/",
    ]
    static let outsideNames = ["QA", "Debug", "Demo", "Catalog", "Bench", "Audition", "Simulated"]

    /// Lines that typed a duration on 2026-12-26, by file. May only go down.
    static let baseline: [String: Int] = [
        "App/AppCoordinator.swift": 1,
        "Packages/Core/CoreNavigation/Sources/CoreNavigation/InteractivePushDriver.swift": 1,
        "Packages/Core/CoreNavigation/Sources/CoreNavigation/SideDrawerContainerViewController.swift": 2,
        "Packages/Core/CoreNavigation/Sources/Transitions/CrossDissolveNavigation.swift": 1,
        "Packages/Core/CoreNavigation/Sources/Transitions/GrabDeformation.swift": 2,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/AppButton.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/AppControl.swift": 3,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/BadgedFaceView.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/FriendsNameLabel.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/HeroBannerFade.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/HoldRingDiscView.swift": 5,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/IconSelectorBar.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/LikesHeartView.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/MonogramAvatarView.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/PagedTabBar.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/PersonListCell.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/PlayPauseGlyph.swift": 3,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/PressFeedback.swift": 5,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/PullToGoBackIndicator.swift": 5,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/SectionHeaderPillButton.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/SectionTitleView.swift": 2,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/SelectorAccessory.swift": 2,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/SkeletonCrossfade.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/ToastBlur.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/ToastOverlay.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/ToastView.swift": 19,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Components/WalletBadgeButton.swift": 1,
        "Packages/Core/DesignSystem/Sources/DesignSystem/Foundation/AppearMotion.swift": 3,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Picker/EmoteKeyboard.swift": 3,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Picker/EmoteTileView.swift": 1,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionPanelCell.swift": 1,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionPanelPull.swift": 5,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionRailSlot.swift": 1,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionRailUnfurl.swift": 3,
        "Packages/Core/EmoteKit/Sources/EmoteKit/Reactions/ReactionRailView+Unfurl.swift": 2,
        "Packages/Core/HeroPage/Sources/HeroPage/HeroBannerView.swift": 2,
        "Packages/Core/HeroPage/Sources/HeroPage/HeroHeaderView.swift": 3,
        "Packages/Core/MediaCore/Sources/MediaCore/LaunchCurtain.swift": 1,
        "Packages/Core/MediaCore/Sources/MediaUI/Person/GroupAvatarView.swift": 1,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/LiveMediaBackdrop.swift": 1,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/MediaCarouselView+Rest.swift": 1,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/MediaCarouselView.swift": 1,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/MediaPageIndicatorView.swift": 1,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/PostGridListRowCell+Hero.swift": 2,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/PostGridListRowCell+SelectMode.swift": 1,
        "Packages/Core/PostGrid/Sources/PostGrid/Cells/PostHistoryRowCell.swift": 1,
        "Packages/Core/PostSurfaces/Sources/PostSurfaces/BarItemContentTransition.swift": 2,
        "Packages/Core/PostSurfaces/Sources/PostSurfaces/Grid/PostGridFlightCard.swift": 1,
        "Packages/Core/PostSurfaces/Sources/PostSurfaces/Grid/PostGridPageView.swift": 2,
        "Packages/Core/PostSurfaces/Sources/PostSurfaces/SnapAuthorIdentityView.swift": 3,
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentRowView+ReplySwipe.swift": 2,
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentRowView.swift": 3,
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentsInputBar+Block.swift": 2,
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentsInputBar+Docking.swift": 3,
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentsInputBar+VoiceOverlay.swift": 4,
        "Packages/Core/ThreadKit/Sources/ThreadKit/CommentsInputBar.swift": 6,
        "Packages/Core/ThreadKit/Sources/ThreadKit/ContentMorphBar.swift": 1,
        "Packages/Core/ThreadKit/Sources/ThreadKit/GlassRound.swift": 2,
        "Packages/Core/ThreadKit/Sources/ThreadKit/QuickComposer+Accessory.swift": 1,
        "Packages/Core/ThreadKit/Sources/ThreadKit/QuickComposer+Rise.swift": 3,
        "Packages/Core/ThreadKit/Sources/ThreadKit/QuickComposer+Take.swift": 2,
        "Packages/Core/ThreadKit/Sources/ThreadKit/SnapSoundBubble.swift": 1,
        "Packages/Core/ThreadKit/Sources/ThreadKit/SoundRecordGlass.swift": 1,
        "Packages/Core/ThreadKit/Sources/ThreadKit/ThreadRowCell.swift": 1,
        "Packages/Core/ThreadKit/Sources/ThreadKit/ThreadRowEffect.swift": 4,
        "Packages/Core/ThreadKit/Sources/ThreadKit/VoiceComposer.swift": 2,
        "Packages/Core/ThreadKit/Sources/ThreadKit/VoiceComposerViews.swift": 3,
        "Packages/Core/VoiceKit/Sources/VoiceKitUI/VoiceView.swift": 1,
        "Packages/Features/Chat/Sources/Chat/Thread/ConversationChannelVeilView.swift": 1,
        "Packages/Features/Chat/Sources/Chat/Thread/ConversationThreadViewController.swift": 3,
        "Packages/Features/Chat/Sources/Chat/Views/ConversationCell.swift": 1,
        "Packages/Features/Feed/Sources/Feed/PostDetail/CommentStream+Toolbar.swift": 2,
        "Packages/Features/Feed/Sources/Feed/PostDetail/CommentStream.swift": 2,
        "Packages/Features/Feed/Sources/Feed/PostDetail/PostDetailViewController+StreamValues.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/PlayheadBar.swift": 6,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapBandRest.swift": 2,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapBrowseStripView.swift": 2,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapChromeMediaStrip.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapCommentEmptyStateView.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapCommentsCoordinator.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapCommentsPreview.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapCommentsSheet.swift": 4,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapFeedViewController.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapMediaAttributionView.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapMediaPageBarView.swift": 7,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapPageTiming.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapPagerDrive.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapScrubPreviewView.swift": 2,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapShortcutRailView.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapSideList.swift": 2,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapSoundSheetPresenter.swift": 1,
        "Packages/Features/Feed/Sources/Feed/Snap/SnapWheelCapsule.swift": 2,
        "Packages/Features/Maps/Sources/Maps/Countries/CountryUnlockSheetViewController.swift": 1,
        "Packages/Features/Maps/Sources/Maps/Countries/ShopStorefrontViewController.swift": 1,
        "Packages/Features/Maps/Sources/Maps/MapsViewController+Diffs.swift": 1,
        "Packages/Features/Maps/Sources/Maps/MapsViewController+MVPFaceMenu.swift": 1,
        "Packages/Features/Maps/Sources/Maps/Views/MapRowCell.swift": 2,
        "Packages/Features/Maps/Sources/Maps/Views/MapRowFoldView.swift": 3,
        "Packages/Features/Maps/Sources/Maps/Views/MapRowNameView.swift": 2,
        "Packages/Features/Maps/Sources/Maps/Views/MapSeamTitleView.swift": 1,
        "Packages/Features/Maps/Sources/Maps/Views/PinCardView.swift": 1,
        "Packages/Features/Notifications/Sources/Notifications/Views/NotificationCell+Select.swift": 2,
        "Packages/Features/Profile/Sources/Profile/Views/ProfileSwitcherMenuView.swift": 2,
        "Packages/Features/Settings/Sources/Settings/Views/Settings/AuthorizedAppsViewController.swift": 1,
        "Packages/Features/Settings/Sources/Settings/Views/Settings/RecentlyDeletedViewController.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Capture/CaptureShutterView.swift": 4,
        "Packages/Features/Upload/Sources/Upload/Capture/CaptureViewController.swift": 7,
        "Packages/Features/Upload/Sources/Upload/Data/BandPop.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/BandChoiceRowView.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Views/Editor/MediaEditorOverlayMode.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Views/LocalThumbnailSlot.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Views/MediaAlbumPageView.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaCropSurfaceView.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaEditorPageCell.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaEditorViewController.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Views/MediaOverlayTrashView.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaPickerViewController.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaPlaybackFlashView.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaTimelineToolsView.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaTimelineTrackView+Collapsed.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/MediaTimelineTrackView+HandleDrag.swift": 3,
        "Packages/Features/Upload/Sources/Upload/Views/PickerGrid/MediaAlbumPageView+Zoom.swift": 1,
        "Packages/Features/Upload/Sources/Upload/Views/PickerGrid/MediaPickerTileView.swift": 2,
        "Packages/Features/Upload/Sources/Upload/Views/SelectedMediaTrayView.swift": 2,
        "Packages/Features/Wallet/Sources/Wallet/WalletRollingNumber.swift": 2,
        "Packages/Features/Wallet/Sources/Wallet/WalletSheetViews.swift": 1,
    ]

    @Test func noNewDurationIsTypedByHand() throws {
        let found = Self.handTyped(in: try Self.sources())
        var problems: [String] = []
        for (path, lines) in found.sorted(by: { $0.key < $1.key }) {
            let allowed = Self.baseline[path] ?? 0
            if lines.count > allowed {
                problems.append(
                    "\(path): \(lines.count) lines type a duration, \(allowed) allowed (lines \(lines.sorted())) — name a role of MotionPace"
                )
            } else if lines.count < allowed {
                problems.append("\(path): \(lines.count) lines type a duration, baseline \(allowed) — lower it to \(lines.count)")
            }
        }
        for path in Self.baseline.keys.sorted() where found[path] == nil {
            problems.append("\(path): types none any more — remove it from the baseline")
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    @Test func theGuardSeesADurationHoweverItIsTyped() {
        func lines(_ source: String, and other: String = "") -> [Int] {
            (Self.handTyped(in: ["A.swift": source, "B.swift": other])["A.swift"] ?? []).sorted()
        }
        #expect(lines("UIView.animate(withDuration: 0.3) { }") == [1])
        #expect(lines("UIView.animate(\n    springDuration: pressed ? 0.2 : 0.4, bounce: 0)") == [2])
        #expect(lines(".animation(.easeOut(duration: 0.2), value: shown)") == [1])
        #expect(lines("layOutVoiceHold(spring: 0.42, bounce: 0.3)") == [1])
        #expect(lines("fade.duration = 0.25\nCATransaction.setAnimationDuration(0.2)\nspin.duration = 8") == [1, 2, 3])
        #expect(lines("static let settle: TimeInterval = 0.25\nUIView.animate(withDuration: Self.settle) { }") == [1])
        #expect(lines("var pace: TimeInterval {\n    slow ? 0.4 : 0.2\n}\nUIView.animate(withDuration: pace) { }") == [2])
        #expect(
            lines("enum BandPop {\n    static let length = 0.28\n}", and: "UIView.animate(withDuration: BandPop.length) { }") == [2]
        )
    }

    @Test func theGuardLeavesTheRestAlone() {
        func isClean(_ source: String) -> Bool { Self.handTyped(in: ["A.swift": source]).isEmpty }
        #expect(isClean("UIView.animate(withDuration: MotionPace.duration(of: .element, .leaving)) { }"))
        #expect(isClean("// UIView.animate(withDuration: 0.3)\nlet page = \"https://x.dev\""))
        #expect(isClean("UIView.addKeyframe(withRelativeStartTime: 0.2, relativeDuration: 0.55) { }"))
        #expect(isClean("static let minimumHold: TimeInterval = 0.4\nhold.minimumPressDuration = 0.3"))
        #expect(isClean("UIView.animate(withDuration: 0, delay: 0.5) { }"))
        #expect(isClean("let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25\nUIView.animate(withDuration: duration) { }"))
    }

    // MARK: - The scan

    /// The app's own sources, by repository-relative path.
    private static func sources() throws -> [String: String] {
        let root = RepoRoot.url
        var result: [String: String] = [:]
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: root.appendingPathComponent(folder)) {
                let full = url.resolvingSymlinksInPath().path
                guard full.hasPrefix(root.path + "/") else { continue }
                let path = String(full.dropFirst(root.path.count + 1))
                guard !outside.contains(where: { "/\(path)".contains($0) }),
                      !outsideNames.contains(where: { url.lastPathComponent.contains($0) }),
                      !contracts.contains(where: { path.hasSuffix($0) }),
                      !ownMotion.keys.contains(where: { path.contains($0) }) else { continue }
                result[path] = try RepoSources.text(of: url)
            }
        }
        return result
    }

    private static let comment = regex(#"(?m)(?<!:)//.*$"#)
    /// A duration's argument, up to the comma or the parenthesis that ends it.
    private static let argument = regex(
        #"(?<![\w.])(?:withDuration|springDuration|perceptualDuration|duration|response|spring|fade)\s*:\s*([^,()\n]*(?:\([^()\n]*\))?[^,()\n]*)"#
    )
    private static let assignment = regex(#"(?:\.duration\s*=(?!=)|setAnimationDuration\()\s*([^\n]*)"#)
    private static let decimal = regex(#"(?<![\w.])\d+\.\d*[1-9]"#)
    private static let number = regex(#"(?<![\w.])(?:\d+\.\d*[1-9]|0*[1-9]\d*)"#)
    private static let name = regex(#"(?<![\w."])(?:[A-Za-z_]\w*\.)*[A-Za-z_]\w*"#)
    private static let type = regex(#"\b(?:enum|struct|class|extension|actor)\s+(\w+)"#)
    private static let value = regex(
        #"\b(?:let|var)\s+(\w+)\s*(?::\s*(?:TimeInterval|CFTimeInterval|Double|CGFloat)\??)?\s*(=|\{)"#
    )
    /// Words of an argument that name no constant.
    private static let words: Set = ["TimeInterval", "CFTimeInterval", "Double", "CGFloat", "nil", "true", "false", "as", "self", "Self"]

    /// The lines of each source that type an animation's duration.
    static func handTyped(in sources: [String: String]) -> [String: Set<Int>] {
        var codes: [String: NSString] = [:]
        var declaring: [String: Set<String>] = [:]
        for (path, text) in sources {
            // Most files animate nothing: neither read further, nor searched.
            let whole = text as NSString
            let code = comment.stringByReplacingMatches(
                in: text, range: NSRange(location: 0, length: whole.length), withTemplate: ""
            ) as NSString
            codes[path] = code
            for match in matches(type, code) { declaring[code.substring(with: match.range(at: 1)), default: []].insert(path) }
        }
        var found: [String: Set<Int>] = [:]
        var named: [String: Set<String>] = [:]
        for (path, code) in codes {
            for (pattern, literal) in [(argument, decimal), (assignment, number)] {
                for match in matches(pattern, code) {
                    let range = match.range(at: 1)
                    let written = code.substring(with: range)
                    if contains(literal, written) { found[path, default: []].insert(line(of: range.location, in: code)) }
                    for word in matches(name, written as NSString) {
                        let parts = (written as NSString).substring(with: word.range).split(separator: ".").map(String.init)
                        guard let last = parts.last, !words.contains(last) else { continue }
                        // `BandPop.duration`: where BandPop is; `Self.settle` or `settle`: here.
                        let owner = parts.count > 1 && parts[0].first?.isUppercase == true && parts[0] != "Self" ? parts[0] : nil
                        for file in owner.map({ declaring[$0] ?? [] }) ?? [path] { named[file, default: []].insert(last) }
                    }
                }
            }
        }
        for (path, names) in named {
            guard let code = codes[path] else { continue }
            for match in matches(value, code) where names.contains(code.substring(with: match.range(at: 1))) {
                let start = match.range.upperBound
                let body = code.substring(with: match.range(at: 2)) == "{" ? block(from: start, in: code) : lineEnd(from: start, in: code)
                var location = start
                for written in code.substring(with: NSRange(location: start, length: body - start)).components(separatedBy: "\n") {
                    if contains(decimal, written), !written.contains("keyboardAnimationDuration") {
                        found[path, default: []].insert(line(of: location, in: code))
                    }
                    location += (written as NSString).length + 1
                }
            }
        }
        return found
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        // A pattern of this file: `theGuardSeesADurationHoweverItIsTyped` runs each.
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern)
    }

    private static func matches(_ pattern: NSRegularExpression, _ code: NSString) -> [NSTextCheckingResult] {
        pattern.matches(in: code as String, range: NSRange(location: 0, length: code.length))
    }

    private static func contains(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func line(of location: Int, in code: NSString) -> Int {
        code.substring(to: location).utf8.reduce(1) { $1 == 0x0A ? $0 + 1 : $0 }
    }

    private static func lineEnd(from start: Int, in code: NSString) -> Int {
        let end = code.range(of: "\n", range: NSRange(location: start, length: code.length - start))
        return end.location == NSNotFound ? code.length : end.location
    }

    /// Where the block opened just before `start` closes.
    private static func block(from start: Int, in code: NSString) -> Int {
        var depth = 1
        var index = start
        while index < code.length {
            switch code.character(at: index) {
            case 0x7B: depth += 1
            case 0x7D: depth -= 1
            default: break
            }
            if depth == 0 { return index }
            index += 1
        }
        return index
    }
}
