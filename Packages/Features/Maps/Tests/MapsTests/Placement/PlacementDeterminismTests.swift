import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// **THE SAME INPUT GIVES THE SAME OUTPUT** (#2627): across runs, input
/// orders, threads and devices.
struct PlacementDeterminismTests {
    /// FNV-1a over every entry's id, tier and offset bits: a layout's
    /// fingerprint, stable across launches (unlike `hashValue`).
    private static func fingerprint(_ layout: PlacementLayout) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ value: UInt64) {
            for shift in stride(from: 0, to: 64, by: 8) {
                hash = (hash ^ ((value >> UInt64(shift)) & 0xff)) &* 0x0000_0100_0000_01B3
            }
        }
        for entry in layout.entries {
            for byte in entry.id.utf8 { mix(UInt64(byte)) }
            mix(UInt64(entry.tier.rawValue))
            mix(UInt64(entry.offset.dx.bitPattern))
            mix(UInt64(entry.offset.dy.bitPattern))
        }
        return hash
    }

    /// A camera whose scale is a power of two, so the fixture's whole input
    /// is exact arithmetic: nothing from the math library, whose last bit may
    /// differ between devices.
    private static let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)

    @Test func theSameSnapshotGivesTheSameLayoutEveryRun() {
        let index = PlacementIndex(PlacementFixtures.Scene.denseCity.candidates)
        let reference = PlacementEngine.layout(Self.camera.snapshot(index))
        for _ in 0..<5 {
            #expect(PlacementEngine.layout(Self.camera.snapshot(index)) == reference)
        }
    }

    @Test func theInputsOrderDoesNotChangeTheLayout() {
        let candidates = PlacementFixtures.Scene.denseCity.candidates
        let reference = PlacementEngine.layout(Self.camera.snapshot(PlacementIndex(candidates)))
        var random = PlacementSeededGenerator(seed: 99)
        for _ in 0..<3 {
            let shuffled = candidates.shuffled(using: &random)
            #expect(PlacementEngine.layout(Self.camera.snapshot(PlacementIndex(shuffled))) == reference)
        }
        #expect(PlacementEngine.layout(Self.camera.snapshot(PlacementIndex(candidates.reversed()))) == reference)
    }

    @Test func offTheMainThreadThePassAnswersTheSame() async {
        let candidates = PlacementFixtures.Scene.denseCity.candidates
        let index = await PlacementOffMain.index(candidates)
        let snapshot = Self.camera.snapshot(index)
        let background = await PlacementOffMain.layout(snapshot)
        #expect(background == PlacementEngine.layout(Self.camera.snapshot(PlacementIndex(candidates))))
    }

    /// ⚠️ A GOLDEN VALUE. The fixture is exact arithmetic and the engine uses
    /// no math-library function, so this fingerprint is the same on every
    /// device and every run. A change here is a change of behaviour: say why
    /// in the PR before updating it.
    @Test func theLayoutsFingerprintIsPinned() {
        let index = PlacementIndex(PlacementFixtures.Scene.denseCity.candidates)
        let layout = PlacementEngine.layout(Self.camera.snapshot(index))
        print("[placement-golden] entries \(layout.entries.count) fingerprint \(Self.fingerprint(layout))")
        #expect(Self.fingerprint(layout) == Self.golden)
    }

    private static let golden: UInt64 = 3_737_919_063_273_825_100
}
