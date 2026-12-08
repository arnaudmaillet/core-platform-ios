import AVFoundation
import Testing
import UIKit
@testable import MediaPlayback

/// The feed's sound: one surface heard at a time, whatever player ends up
/// behind it, under the app's `.ambient` session.
@MainActor
@Suite(.serialized, .exclusiveMediaWork)
struct AudibleSurfaceTests {
    private struct Passthrough: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    private func controller() -> VideoPlaybackController {
        VideoPlaybackController(source: Passthrough(), poolSize: 2, capacity: 2)
    }

    private func surface() -> VideoRenderView {
        let view = VideoRenderView()
        view.frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        return view
    }

    @Test func theAudibleSurfaceIsHeardAndTheOtherIsNot() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let first = surface(), second = surface()
        await controller.play(file, in: first, scope: "first")
        await controller.play(file, in: second, scope: "second")
        defer { controller.stop(first); controller.stop(second) }

        controller.setAudibleSurface(first)
        #expect(controller.isMuted(in: first) == false)
        #expect(controller.isMuted(in: second) == true)

        controller.setAudibleSurface(second)
        #expect(controller.isMuted(in: first) == true, "the page scrolled past is still talking")
        #expect(controller.isMuted(in: second) == false)

        controller.setAudibleSurface(nil)
        #expect(controller.isMuted(in: second) == true, "nothing is audible, yet the last page is heard")
    }

    /// ⚠️ A FRESH BIND STARTS MUTED. The feed names the page before its clip
    /// has a player; whatever is bound there later must still be heard.
    @Test func aPlayerBoundLaterToTheAudibleSurfaceIsHeard() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let view = surface()
        controller.setAudibleSurface(view)
        await controller.play(file, in: view)
        defer { controller.stop(view) }

        #expect(controller.isMuted(in: view) == false)
    }

    /// ⚠️ UNDER `.ambient`: a feed that starts talking on its own respects
    /// the ring switch — unlike `setMuted`, which asks for `.playback`.
    @Test func theFeedsSoundLeavesTheSessionAmbient() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let view = surface()
        await controller.play(file, in: view)
        defer { controller.stop(view); controller.setAudibleSurface(nil) }

        controller.setAudibleSurface(view)
        #expect(controller.isMuted(in: view) == false)
        #expect(AVAudioSession.sharedInstance().category == .ambient)
    }

    /// A clip somebody asked to hear by name keeps its sound when the
    /// audible surface moves on.
    @Test func movingOnDoesNotSilenceAClipHeardByName() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let first = surface(), second = surface()
        await controller.play(file, in: first, scope: "first")
        await controller.play(file, in: second, scope: "second")
        defer { controller.stop(first); controller.stop(second) }

        controller.setAudibleSurface(first)
        controller.setMuted(false, in: first)
        controller.setAudibleSurface(second)
        #expect(controller.isMuted(in: first) == false)
    }

    /// The map's heard clip opening into its page (#2793): the page names
    /// its surface BEFORE it joins the player. Carried, the clip stays heard
    /// through that beat — no micro cut — and is heard through the page once
    /// it joins.
    @Test func aCarriedPlayerStaysHeardUntilTheNamedSurfaceJoinsIt() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let warm = surface(), page = surface()
        await controller.play(file, in: warm, scope: "heard")
        defer { controller.stop(page); controller.stop(warm); controller.setAudibleSurface(nil) }
        controller.setAudibleSurface(warm)

        controller.carryAudible(from: warm)
        controller.setAudibleSurface(page)
        #expect(controller.isMuted(in: warm) == false, "the clip went silent while its page had no player")

        #expect(controller.attachSurface(page, to: file, scope: "heard"))
        #expect(controller.isMuted(in: page) == false, "the page that joined the clip is not heard")
    }

    /// Carried is not forever: another clip bound where the page is heard
    /// silences it, and naming nothing silences it at once.
    @Test func aCarriedPlayerGoesQuietForAnotherClipOrForNothing() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let warm = surface(), page = surface()
        await controller.play(file, in: warm, scope: "heard")
        defer { controller.stop(page); controller.stop(warm); controller.setAudibleSurface(nil) }
        controller.setAudibleSurface(warm)
        controller.carryAudible(from: warm)
        controller.setAudibleSurface(page)
        await controller.play(file, in: page, scope: "other")
        #expect(controller.isMuted(in: warm) == true, "the carried clip talks over the page's own")
        #expect(controller.isMuted(in: page) == false)

        controller.setAudibleSurface(warm)
        controller.carryAudible(from: warm)
        controller.setAudibleSurface(nil)
        #expect(controller.isMuted(in: warm) == true, "naming nothing left the carried clip talking")
    }

    /// The map's heard clip closing back onto the map (#2798): handed to a
    /// carrier before its page pauses, the clip plays on, heard, while the
    /// page's surface holds a still — and the page's pause that follows stops
    /// nothing (paused then played again, the device heard a cut).
    @Test func aClipHandedToACarrierPlaysOnHeard() async throws {
        let controller = controller()
        let file = try await ColourClipWriter.clip()
        let page = surface(), carrier = surface(), empty = surface()
        await controller.play(file, in: page, scope: "heard")
        defer { controller.detachSurface(carrier); controller.stop(page); controller.setAudibleSurface(nil) }
        controller.setAudibleSurface(page)

        #expect(!controller.handAudible(from: empty, to: carrier), "a surface with no player handed something")
        #expect(controller.handAudible(from: page, to: carrier))
        controller.setPaused(true, in: page)
        #expect(controller.currentAudibleSurface === carrier)
        #expect(controller.isMuted(in: carrier) == false, "the handed clip went silent")
        #expect(controller.isPaused(in: carrier) == false, "the page's pause stopped the handed clip")
        #expect(controller.isPaused(in: page) == true, "the page left is playing again")
    }
}
