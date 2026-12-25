import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#3175): the app's state is read in ONE place for all
/// that plays, `AppActivityReader`, and every player follows `AppActivity`.
///
/// Each player used to listen to the system's signals by itself. Most waited for
/// the real background, so the sound went on through the whole swipe home, and a
/// voice message nobody had thought of went on after it. A file that plays and
/// reads `applicationState` or one of the four signals fails.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct PlaybackActivityGuardTests {
    /// File name → why it reads the app's state by itself.
    static let allowed: [String: String] = [
        "AppActivityReader.swift": "the one reader",
        "VoiceRecorder.swift": "a take ends in the real background only, and a glance never touches it",
    ]

    /// The folders where everything plays.
    static let playing = ["/Core/MediaPlayback/Sources/", "/Core/VoiceKit/Sources/", "/Feed/Sources/Feed/Snap/"]

    static func readsTheAppsState(_ code: String) -> Bool {
        code.contains(
            #/\bapplicationState\b|\b(didEnterBackground|willEnterForeground|willResignActive|didBecomeActive)Notification\b/#
                .wordBoundaryKind(.simple)
        )
    }

    /// Whether the file plays: where it stands, or the player it names.
    static func plays(_ code: String, at path: String) -> Bool {
        playing.contains { path.contains($0) } || code.contains(
            #/\b(AVPlayer|AVQueuePlayer|VideoPlaybackController|GridVideoPlaybackCoordinator|FeedSongPlayer|VoicePlayer|AudioFocus)\b/#
                .wordBoundaryKind(.simple)
        )
    }

    @Test func theGuardSeesAPlayerReadingTheAppsState() {
        let code = "center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil)"
        #expect(Self.readsTheAppsState(code))
        #expect(Self.readsTheAppsState("UIApplication.shared.applicationState == .active"))
        #expect(!Self.readsTheAppsState("activity.state == .active"))
        #expect(Self.plays(code, at: "/Packages/Core/MediaPlayback/Sources/MediaPlayback/New.swift"))
        #expect(Self.plays("let pool: VideoPlaybackController", at: "/Packages/Features/Chat/Sources/Chat/New.swift"))
        #expect(!Self.plays(code, at: "/Packages/Features/Upload/Sources/Upload/Drafts/DraftKeeper.swift"))
    }

    @Test func everyPlayerFollowsTheOneReader() throws {
        var found: [String] = []
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: RepoRoot.url.appendingPathComponent(folder))
            where !url.path.contains("/Tests/") && !url.path.contains("/.build/") {
                guard Self.allowed[url.lastPathComponent] == nil else { continue }
                let code = AudiblePlayerGuardTests.stripped(try RepoSources.text(of: url))
                if Self.readsTheAppsState(code), Self.plays(code, at: url.path) { found.append(url.lastPathComponent) }
            }
        }
        #expect(found.isEmpty, "a player listening to the app's state by itself: follow `AppActivity`: \(found.sorted())")
    }
}
