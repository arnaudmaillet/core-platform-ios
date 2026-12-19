import CoreVideo
import Metal
import simd
import Testing
@testable import Maps

/// The heard face on the faces (#2769): its live picture and its halo are
/// a top face's only, the frame aspect-fills the disc, the halo pulses at a
/// steady beat while it is heard and rests faint when it is not, VoiceOver
/// says it.
struct MapFacesHeardTests {
    private static func record(_ model: MapFacesModel, _ id: String, top: Bool) -> MapFaceRecord? {
        guard var record = model.records[id] else { return nil }
        record.tier = top ? .topFirst : .large
        return record
    }

    private static func model() -> MapFacesModel {
        var model = MapFacesModel()
        for id in ["a", "b"] {
            model.upsert(
                id: id, coordinate: PlacementFixtures.paris.coordinate, priority: .init(rank: .rest), isLocked: false
            )
        }
        return model
    }

    /// One face at a time is live, one wears the halo; their flags show on
    /// a top face only.
    @Test func oneFaceIsLiveAndOneWearsTheHalo() throws {
        var model = Self.model()
        model.setLive("a", true)
        model.setHalo("a")
        let top = try #require(Self.record(model, "a", top: true))
        let flags = MapFacesModel.instance(of: top, size: 48).flags
        #expect(flags & MapFaceInstance.Flags.live != 0 && flags & MapFaceInstance.Flags.halo != 0)
        // Out of the three, it is drawn as any face.
        let large = try #require(Self.record(model, "a", top: false))
        let heardBits = MapFaceInstance.Flags.live | MapFaceInstance.Flags.halo
        #expect(MapFacesModel.instance(of: large, size: 48).flags & heardBits == 0)
        // The halo moves alone: the live picture stays where it is.
        model.setHalo("b")
        #expect(model.records["a"]?.isLive == true && model.records["a"]?.wearsHalo == false)
        #expect(model.records["b"]?.isLive == false && model.records["b"]?.wearsHalo == true)
        // A face with no sound wears the halo with no live picture at all.
        model.setLive(nil, false)
        #expect(model.records.values.allSatisfy { !$0.isLive })
        #expect(model.records["b"]?.wearsHalo == true)
        model.setHalo(nil)
        #expect(model.records.values.allSatisfy { !$0.isLive && !$0.wearsHalo })
    }

    /// The flags never touch the corner's bits.
    @Test func theFlagsLeaveTheCornerAlone() {
        #expect(MapFaceInstance.Flags.halo < 1 << MapFaceInstance.Flags.cornerShift)
        let known: [UInt32] = [
            1, 2, 4, 8, MapFaceInstance.Flags.live, MapFaceInstance.Flags.halo, MapFaceInstance.Flags.bubble,
        ]
        #expect(Set(known).count == known.count)
    }

    /// The frame fills the disc: its short side across it, centred.
    @Test func theFrameAspectFillsTheDisc() {
        #expect(MapFacesLive.fill(width: 1_080, height: 1_920) == SIMD2(1, 0.5625))
        #expect(MapFacesLive.fill(width: 1_920, height: 1_080) == SIMD2(0.5625, 1))
        #expect(MapFacesLive.fill(width: 720, height: 720) == SIMD2(1, 1))
        #expect(MapFacesLive.fill(width: 0, height: 10) == SIMD2(1, 1))
    }

    /// The decoder's formats are read; anything else leaves the sheet.
    @Test func theDecodersFormatsAreRead() {
        #expect(MapFacesLive.Format(pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) == .videoRange)
        #expect(MapFacesLive.Format(pixelFormat: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) == .fullRange)
        #expect(MapFacesLive.Format(pixelFormat: kCVPixelFormatType_32BGRA) == .bgra)
        #expect(MapFacesLive.Format(pixelFormat: kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) == .none)
    }

    /// A compressed frame (a device decoder's `&8v0`) or any other format
    /// is converted to a plain `420v` of the heard media's size (420 px a
    /// short side, #2811), and drawn.
    @Test func anUnreadableFrameIsConvertedToTheDiscsSize() throws {
        #expect(MapFacesLive.convertedSize(width: 720, height: 1_280) == (420, 746))
        #expect(MapFacesLive.convertedSize(width: 1_920, height: 1_080) == (746, 420))
        #expect(MapFacesLive.convertedSize(width: 200, height: 300) == (200, 300))
        #expect(MapFacesLive.convertedSize(width: 0, height: 300) == (0, 0))
        let device = try #require(MTLCreateSystemDefaultDevice())
        let live = MapFacesLive()
        live.makeCache(device: device)
        var buffer: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        CVPixelBufferCreate(nil, 720, 1_280, kCVPixelFormatType_32ARGB, attributes, &buffer)
        live.setFrame(try #require(buffer))
        #expect(live.isConverted && live.canDraw)
        let frame = try #require(live.frame)
        #expect(CVPixelBufferGetPixelFormatType(frame) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(CVPixelBufferGetWidth(frame) == 420 && CVPixelBufferGetHeight(frame) == 746)
        #expect(live.bind()?.chroma != nil)
    }

    /// A real frame on a real device wraps with no copy: two planes for the
    /// decoder's format, one for BGRA, and the shader's numbers with them.
    @Test func aFrameWrapsAsTextures() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let live = MapFacesLive()
        live.makeCache(device: device)
        for (format, planes) in [(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, 2), (kCVPixelFormatType_32BGRA, 1)] {
            var buffer: CVPixelBuffer?
            let attributes = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:]]
                as CFDictionary
            CVPixelBufferCreate(nil, 64, 32, format, attributes, &buffer)
            live.setFrame(try #require(buffer))
            #expect(live.canDraw)
            let bound = try #require(live.bind())
            #expect((bound.chroma == nil ? 1 : 2) == planes)
            #expect(bound.keep.textures.count == planes)
            #expect(bound.uniforms.y == 0.5 && bound.uniforms.z == 1)
        }
        live.setFrame(nil)
        #expect(!live.canDraw && live.bind() == nil && live.frameCount == 0)
    }

    // MARK: - The halo

    /// A slow, steady beat, not the sound's loudness: rest at its start,
    /// full half a period in, rest again a period in; calm (3 s or more).
    @Test func theHaloPulsesAtASteadyBeat() {
        let period = MapFaceHalo.period
        #expect(period >= 3)
        #expect(MapFaceHalo.pulse(at: 0) == 0)
        #expect(abs(MapFaceHalo.pulse(at: period / 2) - 1) < 1e-6)
        #expect(abs(MapFaceHalo.pulse(at: period)) < 1e-6)
        #expect(abs(MapFaceHalo.pulse(at: period * 0.25) - MapFaceHalo.pulse(at: period * 1.25)) < 1e-6)
    }

    /// Heard, it follows the beat; silent, it settles to rest and keeps
    /// still; a step of no time moves nothing; a reset starts it over.
    @Test func theHaloPulsesOnlyWhileHeard() {
        var halo = MapFaceHalo()
        var levels: [Float] = []
        for _ in 0..<Int(MapFaceHalo.period * 60) {
            halo.step(heard: true, elapsed: 1.0 / 60)
            levels.append(halo.level)
        }
        #expect((levels.max() ?? 0) > 0.85, "the pulse never reached its top")
        #expect(levels[levels.count / 2] > levels[5] && levels[levels.count / 2] > levels[levels.count - 5])
        for _ in 0..<60 { halo.step(heard: false, elapsed: 1.0 / 60) }
        #expect(halo.level < 0.01, "silent, it kept pulsing")
        let beat = halo.beat
        halo.step(heard: false, elapsed: 1.0 / 60)
        #expect(halo.beat == beat)
        let held = halo.level
        halo.step(heard: true, elapsed: 0)
        #expect(halo.level == held)
        halo.reset()
        #expect(halo.level == 0 && halo.beat == 0)
    }

    /// In the signature gradient; it fades out inside the face's quad
    /// at the smallest top face (60 pt) and grows wider and stronger at the
    /// top of its pulse.
    /// Its gradient turns round the face (#2831): from today's diagonal, a
    /// steady clockwise turn once per `turnPeriod` (a quarter turn takes
    /// up-right to down-right, y down), wrapping at a full turn, a unit
    /// vector all the way, and still under Reduce Motion.
    @Test func theHalosGradientTurnsSlowlyClockwise() {
        let period = MapFaceHalo.turnPeriod
        func close(_ lhs: SIMD2<Float>, _ rhs: SIMD2<Float>) -> Bool { simd_length(lhs - rhs) < 1e-5 }
        #expect((10...12).contains(period), "about 10–12 s a turn")
        #expect(period.truncatingRemainder(dividingBy: MapFaceHalo.period) != 0, "in step with the beat")
        #expect(close(MapFaceHalo.axis(at: 0, reducesMotion: false), MapFaceHalo.restingAxis))
        #expect(close(MapFaceHalo.axis(at: period / 4, reducesMotion: false), SIMD2(0.70710678, 0.70710678)),
                "a quarter turn clockwise")
        #expect(close(MapFaceHalo.axis(at: period * 3.3, reducesMotion: false),
                      MapFaceHalo.axis(at: period * 0.3, reducesMotion: false)), "wraps at a full turn")
        for step in 0..<40 {
            #expect(abs(simd_length(MapFaceHalo.axis(at: Double(step) * 0.37, reducesMotion: false)) - 1) < 1e-5)
        }
        #expect(close(MapFaceHalo.axis(at: period / 4, reducesMotion: true), MapFaceHalo.restingAxis),
                "Reduce Motion keeps today's diagonal")
    }

    @Test func theHaloWearsTheSignatureAndFits() {
        #expect(MapFaceHalo.colour(0x7235FF) == SIMD3<Float>(0x72, 0x35, 0xFF) / 255)
        #expect(MapFaceHalo.start == MapFaceHalo.colour(0x7235FF))
        #expect(MapFaceHalo.end == MapFaceHalo.colour(0x00E5F5))
        let radius: Float = 30
        #expect(MapFaceHalo.fullReach < radius * 0.45)
        #expect(MapFaceHalo.restReach < MapFaceHalo.fullReach)
        #expect(MapFaceHalo.restOpacity < MapFaceHalo.fullOpacity && MapFaceHalo.fullOpacity <= 1)
    }

    /// VoiceOver: "playing sound" on the heard face only.
    @Test func voiceOverSaysWhichFacePlays() {
        #expect(MapFacesAccessibility.label("Post", isHeard: true) == "Post, playing sound")
        #expect(MapFacesAccessibility.label("Post", isHeard: false) == "Post")
    }
}
