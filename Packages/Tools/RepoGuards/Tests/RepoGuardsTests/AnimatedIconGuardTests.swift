import Foundation
import RepoGuards
import Testing

/// NO SCREEN LOADS AN ICON'S ANIMATION ITSELF (#3179): DesignSystem's
/// `AnimatedIcon` takes an icon, its role and what happened, and holds the
/// rules of motion in one place: only a tap, no wait, no jump, Reduce Motion.
///
/// So production code outside `Components/AnimatedIcon/` names neither the
/// animations' folder (`IconMotions`), nor their reader (`IconMotion`), nor
/// makes the piece itself (`AnimatedIcon(`): a site holds one of its hosts,
/// `AnimatedButtonIcon`, `AnimatedBarIcon`, `AnimatedTabIcon` or
/// `AnimatedGlyphIcon`, or asks `AppIconButton.animate(_:)`.
struct AnimatedIconGuardTests {
    static let home = "Packages/Core/DesignSystem/Sources/DesignSystem/Components/AnimatedIcon/"
    /// The manifest copies the folder in the bundle.
    static let manifest = "Packages/Core/DesignSystem/Package.swift"

    static func isScanned(_ path: String) -> Bool {
        path.hasSuffix(".swift") && !path.hasPrefix(home) && path != manifest
            && !["/Tests/", "/.build/", "/Generated/", "UITests/"].contains { path.contains($0) }
    }

    static func breaches(_ source: String) -> [String] {
        guard source.contains("IconMotion") || source.contains("AnimatedIcon(") else { return [] }
        let code = EmptyActionGuardTests.strippingLineComments(source)
        return [#"\bIconMotions?\b"#, #"\bAnimatedIcon\("#].compactMap { shape in
            code.range(of: shape, options: .regularExpression).map { String(code[$0]) }
        }
    }

    @Test func onlyTheSharedPieceReadsAnIconsAnimation() throws {
        let root = RepoRoot.url
        var read = 0
        var problems: [String] = []
        for top in ["App", "Packages"] {
            for file in RepoSources.swiftFiles(under: root.appendingPathComponent(top)) {
                let path = String(file.resolvingSymlinksInPath().path.dropFirst(root.path.count + 1))
                guard Self.isScanned(path) else { continue }
                read += 1
                problems += Self.breaches(try RepoSources.text(of: file)).map { "\(path): \($0)" }
            }
        }
        #expect(read > 100, "the guard reads no source: \(root.path)")
        #expect(
            problems.isEmpty,
            "an icon's animation is played by a host of the shared piece, never read by a screen:\n\(problems.sorted().joined(separator: "\n"))"
        )
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent(Self.home).path), "the shared piece moved: \(Self.home)")
    }

    @Test func theScanFindsTheShapes() {
        for shape in ["IconMotion.of(.heart)", "subdirectory: \"IconMotions\"", "let icon = AnimatedIcon(.star, role: .control)"] {
            #expect(!Self.breaches(shape).isEmpty, "missed: \(shape)")
        }
        for shape in ["AnimatedBarIcon(.star, on: item)", "// AnimatedIcon(.star) is never made here", "likesAction.animate(.heart)"] {
            #expect(Self.breaches(shape).isEmpty, "taken by mistake: \(shape)")
        }
    }
}
