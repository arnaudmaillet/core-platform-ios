import Foundation

/// What happened to a post on its way out, step by step, in a small file of
/// the app's own (#3107): the phone is locked, and nobody is there to look.
///
///     15:41:58.214  woken for the uploads
///     15:41:58.216  background time taken, 29 s
///     15:41:58.302  creating the post
///
/// Read from an iPhone with
/// `xcrun devicectl device copy from --domain-type appDataContainer
/// --domain-identifier cn.wynn.core-platform-ios --source Library/Logs/post-uploads.log`.
///
/// ⚠️ DEBUG ONLY, AND NOTHING OF THE AUTHOR'S: steps, sizes, asset numbers and
/// kinds of errors, never a caption, a place or an address. A Release build
/// writes nothing and does not even make the line.
public enum PublishTrace {
    public static func note(_ line: @autoclosure () -> String) {
        #if DEBUG
        file.write(line())
        #endif
    }

    #if DEBUG
    static let file = PublishTraceFile(
        url: URL.libraryDirectory.appending(path: "Logs/post-uploads.log", directoryHint: .notDirectory)
    )
    #endif
}

#if DEBUG
/// The file behind `PublishTrace`: written a line at a time, on the spot, since
/// the app may be stopped right after. Past `limit` the oldest half goes.
final class PublishTraceFile: @unchecked Sendable {
    let url: URL
    private let limit: Int
    private let lock = NSLock()
    private var hasBegun = false

    init(url: URL, limit: Int = 200_000) {
        self.url = url
        self.limit = limit
    }

    func write(_ line: String, at date: Date = Date()) {
        lock.withLock {
            if !hasBegun {
                hasBegun = true
                begin(at: date)
            }
            append("\(Self.stamp(date))  \(line)\n")
        }
    }

    private func begin(at date: Date) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let old = try? Data(contentsOf: url), old.count > limit {
            // From a whole line on.
            let kept = old.suffix(limit / 2)
            try? Data(kept.drop { $0 != UInt8(ascii: "\n") }.dropFirst()).write(to: url)
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            // Written while the phone is locked.
            FileManager.default.createFile(
                atPath: url.path, contents: nil,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
        }
        append("---- \(date.formatted(.iso8601)), process \(ProcessInfo.processInfo.processIdentifier)\n")
    }

    private func append(_ text: String) {
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(text.utf8))
    }

    private static func stamp(_ date: Date) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: """
                \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\
                \(second: .twoDigits).\(secondFraction: .fractional(3))
                """,
                locale: Locale(identifier: "en_US_POSIX"), timeZone: .current,
                calendar: Calendar(identifier: .gregorian)
            )
        )
    }
}
#endif
