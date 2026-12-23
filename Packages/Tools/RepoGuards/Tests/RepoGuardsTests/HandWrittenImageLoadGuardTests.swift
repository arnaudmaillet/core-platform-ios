import Foundation
import Testing

/// NO HAND-WRITTEN "CACHE, THEN A TASK, THEN A DISSOLVE" OUTSIDE THE LADDER
/// (#1085).
///
/// A picture's arrival is the loading ladder's: `ImageContentView`,
/// `ImageLoadSlot` and `RowImageLoads` read the cache first, load otherwise,
/// and run the transition the contract names (`LoadingLadder.Transition`).
/// A file that reads the cache itself AND animates a cross-dissolve is a host
/// writing that rule a second time — the 0.15 / 0.2 / 0.25 / 0.35 s of the
/// survey, each screen its own.
///
/// A match must be on the list below, with its reason: the hero's sources
/// move in #1088 (the media surface, with the hero hooks), the avatars in
/// #943 (the avatar view). A new one goes through the ladder, or argues its
/// case here.
///
/// A repository guard (`RepoGuards`, #2371): every pull request runs it.
struct HandWrittenImageLoadGuardTests {
    /// File name → why it may stay. Empty since the grid's covers stopped
    /// reading the cache themselves (#3019).
    static let allowed: [String: String] = [:]

    private static var root: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MediaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // MediaCore
            .deletingLastPathComponent() // Core
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repository root
    }

    /// Whether `text` reads the image cache and animates a cross-dissolve.
    static func isHandWrittenLoad(_ text: String) -> Bool {
        text.contains(".cachedImage(for:") && text.contains("transitionCrossDissolve")
    }

    @Test func noHostWritesItsOwnImageArrival() {
        var found: Set<String> = []
        for folder in ["App", "Packages"] {
            let enumerator = FileManager.default.enumerator(
                at: Self.root.appendingPathComponent(folder), includingPropertiesForKeys: nil
            )
            while let url = enumerator?.nextObject() as? URL {
                let path = url.path
                guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/Tests/"),
                      !path.contains("/MediaCore/Sources/MediaUI/Loading/"),
                      url.lastPathComponent != "ImagePipeline.swift" else { continue }
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                if Self.isHandWrittenLoad(text) { found.insert(url.lastPathComponent) }
            }
        }
        let unexplained = found.subtracting(Self.allowed.keys)
        #expect(unexplained.isEmpty, "load through ImageContentView / ImageLoadSlot, or argue the case: \(unexplained.sorted())")
        let stale = Set(Self.allowed.keys).subtracting(found)
        #expect(stale.isEmpty, "these no longer write their own load — drop them from the list: \(stale.sorted())")
    }

    /// The scan cannot pass by matching nothing.
    @Test func thePatternFindsTheShape() {
        let shape = """
        if let cached = pipeline.cachedImage(for: url) { view.image = cached }
        UIView.transition(with: view, duration: 0.25, options: .transitionCrossDissolve) {}
        """
        #expect(Self.isHandWrittenLoad(shape))
        #expect(!Self.isHandWrittenLoad("pipeline.cachedImage(for: url)"))
    }
}
