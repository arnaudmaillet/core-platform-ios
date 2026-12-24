import Foundation
import Testing
@testable import CoreNetworking

/// The steps of a publish, written where they can be read after the fact
/// (#3107).
struct PublishTraceTests {
    private let url = FileManager.default.temporaryDirectory
        .appending(path: "trace-\(UUID().uuidString)/post-uploads.log", directoryHint: .notDirectory)

    private var lines: [String] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    @Test func eachProcessAddsItsLinesUnderItsOwnHeading() {
        let one = PublishTraceFile(url: url)
        one.write("app left")
        one.write("woken")
        PublishTraceFile(url: url).write("app in front")

        #expect(lines.count == 5)
        #expect(lines[0].hasPrefix("----") && lines[3].hasPrefix("----"))
        #expect(lines[1].hasSuffix("  app left") && lines[4].hasSuffix("  app in front"))
        // 15:41:58.214
        #expect(lines[1].prefix { $0 != " " }.count == 12)
    }

    @Test func theOldestHalfGoesPastTheLimit() {
        let first = PublishTraceFile(url: url)
        for step in 0..<40 { first.write("step \(step)") }
        PublishTraceFile(url: url, limit: 200).write("new")

        #expect(lines.count < 10)
        #expect(!lines.contains { $0.hasSuffix("step 0") })
        #expect(lines.contains { $0.hasSuffix("step 39") } && lines.last?.hasSuffix("new") == true)
    }
}
