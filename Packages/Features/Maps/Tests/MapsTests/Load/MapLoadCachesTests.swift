import CacheKit
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing

/// Level 1 of the load suite (#3128): the covers a long journey decodes stay
/// under their ceiling, fall at a memory warning, and fill again below it.
struct MapLoadCachesTests {
    @Test func aWarningAndTheBackgroundEmptyTheCoversWhichFillAgainBelowTheirCeiling() async throws {
        // The coordinator's own budget for the decoded covers: the smallest
        // phone's, which forty full covers pass well over.
        let memory: UInt64 = 1 << 30
        let ceiling = MemoryBudget.decodedImages.bytes(physicalMemory: memory)
        let coordinator = CacheCoordinator(
            device: CacheDevice(physicalMemory: { memory }, availableDiskCapacity: { nil })
        )
        let pipeline = ImagePipeline(fetcher: PlaceholderImageFetcher(), coordinator: coordinator)
        func bytes() -> Int { coordinator.usage().usage(of: "images.decoded", medium: .memory)?.bytes ?? -1 }
        /// Forty covers seen, one after the other.
        func journey(_ name: String) async throws -> Int {
            var (most, decoded) = (0, 0)
            for index in 0..<40 {
                let url = try #require(URL(string: "mock://cover/\(name)-\(index)?w=400&h=400"))
                let image = try #require(try await pipeline.image(for: url).cgImage)
                decoded += image.bytesPerRow * image.height
                most = max(most, bytes())
            }
            #expect(decoded > ceiling, "the journey never reaches the ceiling")
            return most
        }

        let first = try await journey("first")
        #expect(first > 0 && first <= ceiling)
        let full = bytes()
        coordinator.handle(.memoryWarning)
        #expect(bytes() < full, "a memory warning left the covers")
        coordinator.handle(.didEnterBackground)
        coordinator.handle(.willEnterForeground)
        let again = try await journey("again")
        #expect(again > 0 && again <= ceiling, "filled again past its ceiling")
    }
}
