import Foundation
import RepoGuards
import Testing

/// ⚠️ A REPO-WIDE GUARD (#3173): one sound at a time in the whole app, and one
/// owner of it, `AudioFocus` (CoreModels). Whatever can be heard goes through
/// it: it takes the floor, or follows it and holds when somebody else does.
///
/// A player made elsewhere is a sound nobody can stop: a video used to go on
/// under a voice comment. So a file that makes an audible player, or that takes,
/// gives back or changes the audio session, is listed below with how it answers
/// to the owner, and a new one fails until it is.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct AudiblePlayerGuardTests {
    /// File name → how what it plays answers to `AudioFocus`.
    static let players: [String: String] = [
        "PlaybackSignposts.swift": "the pool's players: `VideoPlaybackController` follows the floor, its screens hold",
        "FeedSongPlayer.swift": "a post's song: `SnapSoundPlayback` follows the floor, the map's face through `MapHeardFace`",
        "SoundSheetViewController.swift": "the sound sheet's track: `SoundSheetTrackHolds` follows the floor",
        "VoicePlayer.swift": "a voice: takes the floor as `.voice`",
        "ThreadVideoPlayer.swift": "a message's video: follows the floor",
        "CaptureSoundPlayer.swift": "filming to a sound: takes the floor as `.recording`",
        "UISound.swift": "the interface's own ticks, outside of the contract",
    ]

    /// File name → why it touches the audio session.
    static let sessions: [String: String] = [
        "VoiceAudioSession.swift": "a voice's and a take's session, claimed once the floor is theirs",
        "FeedSoundSession.swift": "the media's session, and whether it is heard",
        "VideoPlaybackController.swift": "the category the app starts in",
        "VideoPlaybackController+Sound.swift": "the media's category, put back while everything still holds",
        "VideoPlaybackController+Background.swift": "Background Play",
    ]

    /// Whether `code`, its comments stripped, makes a player that can be heard,
    /// or is one.
    static func makesAPlayer(_ code: String) -> Bool {
        code.contains(
            #/\bAV(Queue)?Player\(|\bAVAudio(Player|Engine)\(|\bAVPlayerLooper\(|\bclass\s+\w+\s*:\s*AV(Queue)?Player\b/#
                .wordBoundaryKind(.simple)
        )
    }

    /// Whether `code` takes, gives back or changes the audio session.
    static func touchesTheSession(_ code: String) -> Bool {
        code.contains("AVAudioSession") && code.contains(#/\.setActive\(|\.setCategory\(/#)
    }

    static func stripped(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.drop { $0 == " " || $0 == "\t" }.hasPrefix("//") }
            .joined(separator: "\n")
    }

    @Test func theGuardSeesAPlayerAndASessionAndNotTheRest() {
        #expect(Self.makesAPlayer("let player = AVPlayer(url: url)"))
        #expect(Self.makesAPlayer("private let engine = AVAudioEngine()"))
        #expect(Self.makesAPlayer("final class LoudPlayer: AVPlayer {"))
        #expect(!Self.makesAPlayer("let screen = AVPlayerViewController()"))
        #expect(!Self.makesAPlayer("func hold(_ player: AVPlayer, fading: Bool) {"))
        #expect(!Self.makesAPlayer(Self.stripped("    /// `AVQueuePlayer()` loops.")))
        #expect(Self.touchesTheSession("try AVAudioSession.sharedInstance().setActive(true)"))
        #expect(!Self.touchesTheSession("autoplay.setActive(true)"))
        #expect(!Self.touchesTheSession("let silent = AVAudioSession.sharedInstance().isOtherAudioPlaying"))
    }

    @Test func whateverIsHeardAnswersToTheOneOwner() throws {
        var players: Set<String> = [], sessions: Set<String> = []
        for folder in ["App", "Packages"] {
            for url in RepoSources.swiftFiles(under: RepoRoot.url.appendingPathComponent(folder))
            where !url.path.contains("/Tests/") && !url.path.contains("/.build/") {
                let text = try RepoSources.text(of: url)
                guard text.contains("AV") else { continue }
                let code = Self.stripped(text)
                if Self.makesAPlayer(code) { players.insert(url.lastPathComponent) }
                if Self.touchesTheSession(code) { sessions.insert(url.lastPathComponent) }
            }
        }
        let newPlayers = players.subtracting(Self.players.keys).sorted()
        let newSessions = sessions.subtracting(Self.sessions.keys).sorted()
        #expect(newPlayers.isEmpty, "a player nobody can stop: take or follow `AudioFocus`, then list it: \(newPlayers)")
        #expect(newSessions.isEmpty, "the audio session has its owners (`AudioFocus`): \(newSessions)")
        let gone = Set(Self.players.keys).subtracting(players).union(Set(Self.sessions.keys).subtracting(sessions))
        #expect(gone.isEmpty, "no longer there, take them off the list: \(gone.sorted())")
    }
}
