import CoreGraphics
import Foundation
import Metal
import Testing
@testable import Maps

/// The heard face's speaker is part of its badge (#3070, the owner's device
/// 2026-12-21: as the heard face shrank back, its cut's dark disc went up
/// with it while the speaker, a view on its own disc, stayed below and faded
/// there — two discs, then a ghost on the map). The shader draws the glyph
/// in the cut, by what the face draws: it follows the face to the end, in
/// its cut, both ways, and under Reduce Motion cross-fades in place.
struct MapSpeakerInItsCutTests {
    typealias Kind = MapBadgeCrossFadeTests.Kind

    /// One frame of face `a` as the GPU gets it: its speaker's share and its
    /// cut (points).
    struct Sample: Equatable {
        let speaker: Double
        let cut: Double
    }

    /// `a` heard (`seats`) at `from`, then — the sound gone to another face
    /// (`leaves`) or come to it — laid at `to`, frame by frame at 60 Hz.
    func samples(
        _ kind: Kind, from: PlacementTier, to: PlacementTier, seatsAfter: Bool, reduceMotion: Bool = false
    ) -> [Sample] {
        let fixture = MapBadgeCrossFadeTests()
        var model = fixture.model(kind, tier: from, reduceMotion: reduceMotion, seats: !seatsAfter)
        func sample() -> Sample {
            let face = fixture.face(model)
            return Sample(speaker: Double(face?.speaker ?? -1), cut: Double(face?.mark ?? -1))
        }
        var samples = [sample()]
        var now = 6.0
        model.setSeat(seatsAfter ? "a" : nil)
        model.apply(fixture.layout(to), at: now)
        for _ in 0..<90 {
            now += MapBadgeCrossFadeTests.frame
            model.step(at: now)
            model.stepMarks(at: now)
            samples.append(sample())
        }
        return samples
    }

    /// ⚠️ THE OWNER'S CASE: a heard face shrinking back as another takes
    /// the sound keeps its speaker seated in its cut, frame by frame, until
    /// its share is 0 — never stopped on the first frame, never shown with no
    /// cut to sit in, never jumping.
    @Test(arguments: Kind.allCases)
    func aFaceLeavingTheHeardLookKeepsItsSpeakerSeatedTillItsShareIsZero(kind: Kind) {
        let samples = samples(kind, from: .topFirst, to: .topSecond, seatsAfter: false)
        let speakers = samples.map(\.speaker)
        #expect(abs((speakers.first ?? 0) - 1) < 0.01, "the heard face shows no speaker: \(speakers)")
        #expect((speakers.last ?? 1) == 0, "the speaker is left on the shrunk face: \(speakers)")
        #expect(speakers.filter { $0 > 0.01 }.count >= 5, "it stopped at once: \(speakers)")
        for sample in samples where sample.speaker > 0 {
            #expect(sample.cut >= 1, "a speaker with no cut to sit in: \(samples)")
        }
        #expect(zip(speakers, speakers.dropFirst()).allSatisfy { $1 <= $0 + 1e-9 }, "it came back: \(speakers)")
        let step = zip(speakers, speakers.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(step <= MapBadgeCrossFadeTests.largestStep, "it jumped: \(speakers)")
    }

    /// Growing into the heard look, the speaker fades in in its cut as the
    /// face grows.
    @Test(arguments: Kind.allCases)
    func aFaceGrowingIntoTheHeardLookFadesItsSpeakerInInItsCut(kind: Kind) {
        let samples = samples(kind, from: .topSecond, to: .topFirst, seatsAfter: true)
        let speakers = samples.map(\.speaker)
        #expect((speakers.first ?? 1) == 0 && abs((speakers.last ?? 0) - 1) < 0.01, "\(speakers)")
        for sample in samples where sample.speaker > 0 {
            #expect(sample.cut >= 1, "a speaker with no cut to sit in: \(samples)")
        }
        let step = zip(speakers, speakers.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(step <= MapBadgeCrossFadeTests.largestStep, "it popped in: \(speakers)")
    }

    /// Under Reduce Motion the face's size jumps: the speaker cross-fades
    /// in place, both ways, in a cut that holds it all along.
    @Test(arguments: Kind.allCases)
    func underReduceMotionTheSpeakerCrossFadesInPlace(kind: Kind) {
        for (from, to, seats) in [(PlacementTier.topFirst, PlacementTier.topSecond, false),
                                  (.topSecond, .topFirst, true)] {
            let samples = samples(kind, from: from, to: to, seatsAfter: seats, reduceMotion: true)
            let speakers = samples.map(\.speaker)
            let fading = speakers.filter { $0 > 0.01 && $0 < 0.99 }.count
            #expect(fading >= 5, "\(from) → \(to): no cross-fade: \(speakers)")
            for sample in samples where sample.speaker > 0 {
                #expect(sample.cut >= 1, "\(from) → \(to): a speaker with no cut: \(samples)")
            }
        }
    }

    /// A soundless face has no seat: no speaker, whatever its size.
    @Test func aSoundlessFaceShowsNoSpeaker() throws {
        let heard = MapBadgeCrossFadeTests().model(.media, tier: .topFirst, seats: false)
        #expect(try #require(MapBadgeCrossFadeTests().face(heard)).speaker == 0)
    }

    /// The glyph turns muted over a short cross-fade, in the badge; the first
    /// state known is there at once.
    @Test func theMutedGlyphCrossFades() {
        var mute = MapSpeakerMute()
        mute.set(true, animated: false)
        #expect(mute.value == 1)
        mute.set(false, animated: true)
        var values: [Double] = []
        var now = 0.0
        for _ in 0..<20 {
            mute.step(at: now)
            values.append(mute.value)
            now += 1.0 / 60
        }
        #expect(values.last == 0 && values.contains { $0 > 0.1 && $0 < 0.9 }, "\(values)")
    }

    /// The glyphs' texture holds both speakers, centred in their tiles, and
    /// they differ; the faces' shader draws them in the badge.
    @Test @MainActor func theGlyphsAreDrawnInTheBadge() throws {
        let side = 64
        let bytes = MapSpeakerGlyphs.coverage(side: side)
        func tile(_ index: Int) -> [UInt8] {
            (0..<side).flatMap { row in
                let start = row * side * 2 + index * side
                return bytes[start..<(start + side)]
            }
        }
        let on = tile(0), muted = tile(1)
        #expect(on.contains { $0 > 200 } && muted.contains { $0 > 200 }, "a glyph is missing")
        #expect(on != muted, "the muted glyph is the sound on's")
        // Nothing at the tiles' edges: the shader's square never bleeds.
        let last = side - 1
        let edge = (0..<side).flatMap { (index: Int) -> [UInt8] in
            let row = index * side
            return [on[index], on[row], on[row + last], on[last * side + index]]
        }
        #expect(edge.allSatisfy { $0 == 0 }, "the glyph touches its tile's edge")
        let source = MapFacesShaders.source
        #expect(source.contains("speakerGlyph(") && source.contains("[[texture(8)]]"))
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let glyphs = MapSpeakerGlyphs()
        glyphs.makeTexture(device: device)
        #expect(glyphs.texture?.mipmapLevelCount == MapSpeakerGlyphs.levels)
    }
}
