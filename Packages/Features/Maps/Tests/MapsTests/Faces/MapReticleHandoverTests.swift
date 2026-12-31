import CoreGraphics
import Foundation
import Metal
import simd
import Testing
@testable import Maps

/// The reticle hands over to the heard face (#3073): its ring morphs in
/// place into the halo of the face under it — once per new heard face, out
/// at once as the map moves again, none under Reduce Motion — and the
/// reticle is drawn above the faces while the viewer aims, under them at
/// rest, changing layer only faded out.
struct MapReticleHandoverTests {
    /// A frame at 60 Hz.
    static let frame = 1.0 / 60

    /// `handover` stepped from `start` for `frames` frames, the face `halo`
    /// heard and shown, the map at rest: each frame's event.
    static func run(
        _ handover: inout MapReticleHandover, halo: String? = "a", from start: Double, frames: Int,
        aiming: Bool = false, reduceMotion: Bool = false
    ) -> [MapReticleHandover.Event?] {
        (0..<frames).map { index in
            handover.step(halo: halo, haloShown: true, aiming: aiming, reticle: true, reduceMotion: reduceMotion,
                          now: start + Double(index) * frame)
        }
    }

    /// A face heard under the reticle receives the ring: the morph begins on
    /// that frame, lands once after its duration — one light tap — and the
    /// reticle is back after its return; the same face heard on plays
    /// nothing again.
    @Test func aFaceHeardUnderTheReticleReceivesTheRingOnce() {
        var handover = MapReticleHandover()
        let events = Self.run(&handover, from: 10, frames: 60)
        #expect(events.first == .began("a"))
        #expect(events.filter { $0 == .landed }.count == 1, "\(events)")
        let landed = events.firstIndex(of: .landed) ?? 0
        #expect(abs(Double(landed) * Self.frame - MapReticleMorph.duration) < Self.frame * 1.5)
        #expect(handover.morph == nil, "the hand-over never ends")
        #expect(Self.run(&handover, from: 11, frames: 30).allSatisfy { $0 == nil }, "it played again")
    }

    /// While the viewer aims nothing plays; the map moving again during the
    /// morph cancels it at once, and the next face heard receives the ring
    /// anew — the same face too, heard again at the next rest.
    @Test func theMapMovingAgainCancelsItAtOnce() {
        var handover = MapReticleHandover()
        #expect(Self.run(&handover, from: 0, frames: 10, aiming: true).allSatisfy { $0 == nil })
        _ = Self.run(&handover, from: 1, frames: 5)
        #expect(handover.morph != nil)
        _ = Self.run(&handover, from: 1.1, frames: 1, aiming: true)
        #expect(handover.morph == nil && handover.blend(at: 1.1) == nil, "a ring left over")
        #expect(handover.reticleOpacity(at: 1.1) == 1 && handover.reticleAbove(aiming: true, at: 1.1))
        #expect(Self.run(&handover, from: 2, frames: 1).first == .began("a"), "heard again, nothing played")
    }

    /// A pick that changes mid-way cancels it: the new face's halo as usual,
    /// no ring left over.
    @Test func aPickChangingMidWayCancelsIt() {
        var handover = MapReticleHandover()
        _ = Self.run(&handover, from: 0, frames: 5)
        let events = Self.run(&handover, halo: "b", from: 0.1, frames: 30)
        #expect(events.allSatisfy { $0 == nil } && handover.morph == nil, "\(events)")
    }

    /// A face heard away from the reticle (a debug pick's) takes its halo as
    /// usual: the ring morphs only into the face under it, and not later
    /// when it comes onto it, its halo already lit.
    @Test func aFaceHeardAwayFromTheReticleGetsNoRing() {
        var handover = MapReticleHandover()
        let away = handover.step(halo: "a", haloShown: true, onReticle: false, aiming: false, reticle: true,
                                 reduceMotion: false, now: 0)
        #expect(away == nil && handover.morph == nil)
        #expect(Self.run(&handover, from: 0.1, frames: 10).allSatisfy { $0 == nil }, "it played once on the reticle")
    }

    /// Under Reduce Motion: no morph — the halo cross-fades in, the reticle
    /// stays.
    @Test func underReduceMotionNothingMorphs() {
        var handover = MapReticleHandover()
        let events = Self.run(&handover, from: 0, frames: 40, reduceMotion: true)
        #expect(events.allSatisfy { $0 == nil } && handover.morph == nil)
        #expect(handover.reticleOpacity(at: 0.2) == 1)
    }

    /// Out while the map goes to a post and back at the rest (#3235), from
    /// where it stands: turned round half way, it never jumps.
    @Test func theReticleLeavesForTheWayToAPost() {
        var handover = MapReticleHandover()
        #expect(handover.reticleOpacity(at: 0) == 1 && !handover.isMoving(at: 0))
        handover.fade.set(away: true, at: 1)
        #expect(handover.reticleOpacity(at: 1) == 1 && handover.isMoving(at: 1.05))
        let half = handover.reticleOpacity(at: 1.06)
        #expect(half > 0.3 && half < 0.7)
        #expect(handover.reticleOpacity(at: 1 + MapReticleFade.duration) == 0 && !handover.isMoving(at: 1.2))
        // Told again on the way: nothing starts over.
        handover.fade.set(away: true, at: 1.3)
        #expect(handover.reticleOpacity(at: 1.3) == 0)
        handover.fade.set(away: false, at: 2)
        #expect(handover.reticleOpacity(at: 2) == 0 && handover.reticleOpacity(at: 2.2) == 1)

        var caught = MapReticleHandover()
        caught.fade.set(away: true, at: 1)
        caught.fade.set(away: false, at: 1.06)
        #expect(abs(caught.reticleOpacity(at: 1.06) - half) < 1e-9, "a jump")
        #expect(caught.reticleOpacity(at: 1.2) == 1)
    }

    /// At rest it waits for the post's face to settle over it; a finger
    /// landing meanwhile brings it back at once.
    @Test func atRestTheReticleComesBackOnceThePostHasSettled() {
        var handover = MapReticleHandover()
        handover.fade.set(away: true, at: 0)
        handover.fade.set(away: false, at: 1, after: 0.4)
        #expect(handover.reticleOpacity(at: 1.39) == 0 && handover.isMoving(at: 1.39), "its frames go on")
        #expect(handover.reticleOpacity(at: 1.4 + MapReticleFade.duration) == 1)
        // A second rest does not put it off.
        var again = handover
        again.fade.set(away: false, at: 1.2, after: 0.4)
        #expect(again == handover)
        handover.fade.set(away: false, at: 1.1)
        #expect(handover.reticleOpacity(at: 1.1 + MapReticleFade.duration) == 1, "aiming without a reticle")
    }

    /// Away, the reticle has no ring to hand over: the post heard on the way
    /// takes its halo as usual, and no ring comes late, once it is back.
    @Test func noRingIsHandedOverWhileTheReticleIsAway() {
        var handover = MapReticleHandover()
        handover.fade.set(away: true, at: 0)
        #expect(Self.run(&handover, from: 0.05, frames: 20).allSatisfy { $0 == nil } && handover.morph == nil)
        handover.fade.set(away: false, at: 0.5)
        #expect(Self.run(&handover, from: 0.5, frames: 30).allSatisfy { $0 == nil }, "a ring come late")
        // Aimed at anew, the reticle there: it hands over again.
        _ = Self.run(&handover, from: 2, frames: 1, aiming: true)
        #expect(Self.run(&handover, from: 2.1, frames: 1).first == .began("a"))
    }

    /// The reticle fades out as its ring leaves it and back in once the
    /// morph has ended; it is drawn above the faces while the viewer aims
    /// and till it has faded out, under them after — so it never jumps
    /// layer while it shows.
    @Test func theReticleFadesOutAboveThenComesBackUnder() {
        let morph = MapReticleMorph(faceID: "a", start: 0)
        #expect(morph.reticleOpacity(at: 0) == 1 && morph.reticleAbove(at: 0))
        let out = MapReticleMorph.duration * MapReticleMorph.fadeOutShare
        #expect(morph.reticleOpacity(at: out) == 0 && !morph.reticleAbove(at: out))
        #expect(morph.reticleOpacity(at: MapReticleMorph.duration) == 0)
        let back = MapReticleMorph.duration + MapReticleMorph.returnDuration
        #expect(morph.reticleOpacity(at: back) == 1 && morph.isOver(at: back))
        // Above only while it shows at all.
        for step in 0...100 {
            let now = back * Double(step) / 100
            if morph.reticleOpacity(at: now) > 0.001, morph.reticleOpacity(at: now) < 1, now > out {
                #expect(!morph.reticleAbove(at: now))
            }
        }
        let resting = MapReticleHandover()
        #expect(resting.reticleAbove(aiming: true, at: 0) && !resting.reticleAbove(aiming: false, at: 0))
    }

    /// The blend at its two ends (#3073's done-when): the reticle's circle,
    /// 18 pt, 1.5 pt wide, at 0; the face's halo — its shape, its reach — at
    /// 1. Eased out, it never goes back.
    @Test func theBlendIsTheReticleAtZeroAndTheHaloAtOne() {
        #expect(MapReticleBlend.distance(ring: 3, halo: -7, blend: 0) == 3)
        #expect(MapReticleBlend.distance(ring: 3, halo: -7, blend: 1) == -7)
        #expect(MapReticleBlend.width(blend: 0) == 1.5)
        #expect(MapReticleBlend.width(blend: 1) == Double(MapFaceHalo.restReach))
        #expect(abs(MapReticleBlend.ringRadius * 2 + MapReticleBlend.ringWidth - 18) < 1e-9)
        let morph = MapReticleMorph(faceID: "a", start: 0)
        let blends = stride(from: 0.0, through: MapReticleMorph.duration, by: Self.frame).map { morph.blend(at: $0) }
        #expect(blends.first == 0 && morph.blend(at: MapReticleMorph.duration) == 1)
        #expect(zip(blends, blends.dropFirst()).allSatisfy { $1 >= $0 }, "\(blends)")
    }

    // MARK: - The shader

    /// On the GPU, the halo's pass at the blend's two ends: at 0 the
    /// reticle's white ring round the reticle — over the face it lies on,
    /// nothing off it; at 1 the halo exactly, the ring gone, and on the last
    /// frame of the morph the halo round its face — the morph IS the halo
    /// there (drawn over the faces, it shows nothing inside its face, which
    /// covers the halo's pass under it).
    @Test func theShadersMorphIsTheRingAtZeroAndTheHaloAtOne() throws {
        guard let gpu = MapHaloColourGPU() else { return }
        let face = MapFaceSlot(id: "a", centre: CGPoint(x: 200, y: 300), radius: 40, isDot: false, tier: .topFirst)
        var halo = MapHaloHandoffUniforms.resting(
            on: MapHaloShape(face), level: 0, brightness: 1, viewSize: CGSize(width: 400, height: 800)
        )
        halo.cuts.w = 3
        let reticle = CGPoint(x: 205, y: 310)
        var start = halo, end = halo, almost = halo
        start.fromReticle(at: reticle, blend: 0)
        end.fromReticle(at: reticle, blend: 1)
        almost.fromReticle(at: reticle, blend: 0.9999)
        let ring = (0..<16).map { index -> SIMD2<Float> in
            let angle = Double(index) / 16 * 2 * .pi
            return SIMD2(Float(reticle.x + MapReticleBlend.ringRadius * cos(angle)),
                         Float(reticle.y + MapReticleBlend.ringRadius * sin(angle)))
        }
        let off = [SIMD2<Float>(205, 304), SIMD2(205, 316), SIMD2(199, 310), SIMD2(211, 310)]
        let onRing = try gpu.colours(ring, halo: start)
        for colour in onRing {
            // White at the reticle's opacity, over its soft shadow.
            #expect(abs(colour.x - Float(MapReticleBlend.opacity)) < 0.02, "the ring isn't the reticle's: \(colour)")
            #expect(colour.x == colour.y && colour.y == colour.z, "the ring isn't white: \(colour)")
            #expect(colour.w >= colour.x && colour.w < colour.x + 0.1, "the ring's shadow: \(colour)")
        }
        // Off the ring, no white: at most the edge of its soft shadow.
        let beside = try gpu.colours(off, halo: start)
        #expect(beside.allSatisfy { $0.x < 0.02 && $0.w < 0.15 }, "the ring at 0 is not a thin ring: \(beside)")
        let samples = ring + off + [SIMD2(200, 250), SIMD2(245, 300), SIMD2(200, 346)]
        #expect(try gpu.colours(samples, halo: end) == gpu.colours(samples, halo: halo), "at 1 it is not the halo")
        // Round the face, where the halo shows: 1 to 6 pt off its edge.
        let round = (0..<24).map { index -> SIMD2<Float> in
            let angle = Double(index) / 24 * 2 * .pi, distance = 41 + Double(index % 6)
            return SIMD2(Float(200 + distance * cos(angle)), Float(300 + distance * sin(angle)))
        }
        for (morph, plain) in zip(try gpu.colours(round, halo: almost), try gpu.colours(round, halo: halo)) {
            #expect(simd_distance(morph, plain) < 0.003, "the last frame jumps to the halo: \(morph) \(plain)")
        }
        // Inside the face, nothing: the face covers the halo under it.
        #expect(try gpu.colours([SIMD2(200, 300), SIMD2(220, 320)], halo: almost).allSatisfy { $0.w < 0.003 })
    }
}

/// The halo's pass on the GPU (#3073): `handoffColour` at points, as
/// `handoffFragment` runs it.
struct MapHaloColourGPU {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLComputePipelineState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let kernel = """

        kernel void haloColourTwin(constant HandoffUniforms &h [[buffer(0)]],
                                   device const float2 *points [[buffer(1)]],
                                   device float4 *output [[buffer(2)]], uint id [[thread_position_in_grid]]) {
            float4 fromTip; float4 fromDirs; float4 toTip; float4 toDirs;
            handoffTips(h, fromTip, fromDirs, toTip, toDirs);
            output[id] = handoffColour(points[id], h, fromTip, fromDirs, toTip, toDirs);
        }
        """
        guard let library = try? device.makeLibrary(source: MapFacesShaders.source + kernel, options: nil),
              let function = library.makeFunction(name: "haloColourTwin"),
              let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
        (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
    }

    func colours(_ points: [SIMD2<Float>], halo: MapHaloHandoffUniforms) throws -> [SIMD4<Float>] {
        let count = points.count
        let output = try #require(device.makeBuffer(length: MemoryLayout<SIMD4<Float>>.stride * max(count, 1)))
        let buffer = try #require(queue.makeCommandBuffer())
        let encoder = try #require(buffer.makeComputeCommandEncoder())
        encoder.setComputePipelineState(pipeline)
        var uniforms = halo
        encoder.setBytes(&uniforms, length: MemoryLayout<MapHaloHandoffUniforms>.stride, index: 0)
        encoder.setBytes(points, length: MemoryLayout<SIMD2<Float>>.stride * max(count, 1), index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        encoder.dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)
        )
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        let bound = output.contents().bindMemory(to: SIMD4<Float>.self, capacity: count)
        return (0..<count).map { bound[$0] }
    }
}
