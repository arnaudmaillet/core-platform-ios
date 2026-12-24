import Foundation

/// The repository's sources, walked and read once for every guard (#3152).
///
/// Each guard used to walk `App/` and `Packages/` and read the 2,000 Swift
/// files again: fifty walks a run. The guards only read, so one walk and one
/// read of each file answer them all.
public enum RepoSources {
    /// Every Swift file under `folder`, build products aside. A folder that
    /// does not exist holds none.
    public static func swiftFiles(under folder: URL) -> [URL] {
        cache.files(under: folder)
    }

    /// The file's text.
    public static func text(of file: URL) throws -> String {
        try cache.text(of: file)
    }

    private static let cache = Cache()

    /// Guards run in parallel: a lock around each dictionary, none held while
    /// a file is read.
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private let walking = NSLock()
        private var walks: [String: [URL]] = [:]
        private var texts: [String: String] = [:]

        func files(under folder: URL) -> [URL] {
            // One walk at a time, so the guards that start together share it.
            walking.withLock {
                if let known = walks[folder.path] { return known }
                var files: [URL] = []
                let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
                while let url = enumerator?.nextObject() as? URL {
                    if url.lastPathComponent == ".build" {
                        enumerator?.skipDescendants()
                    } else if url.pathExtension == "swift" {
                        files.append(url)
                    }
                }
                walks[folder.path] = files
                return files
            }
        }

        func text(of file: URL) throws -> String {
            if let known = lock.withLock({ texts[file.path] }) { return known }
            let text = try String(contentsOf: file, encoding: .utf8)
            lock.withLock { texts[file.path] = text }
            return text
        }
    }
}
