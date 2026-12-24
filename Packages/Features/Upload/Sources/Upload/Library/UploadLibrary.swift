import Foundation
import LaunchArguments

/// Which library the upload flow, and the publishes behind it, read.
@MainActor
enum UploadLibrary {
    /// The real library, unless a DEBUG build was asked for a made-up one.
    ///
    /// `-upload-fake-library <count>` stands in a synthetic library, for the
    /// reason `-mock-compose-demo` draws its own gradient: a simulator's own
    /// library is six stock images deep, which is too few to photograph a
    /// numbered selection or a tray that scrolls.
    static func make(fakeClips: FakeLibraryClips?) -> any MediaLibraryRecalling {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let count = LaunchArgument.uploadFakeLibrary.intValue(in: arguments), let fakeClips {
            return DebugMediaLibrary(count: count, clips: fakeClips)
        }
        #endif
        return PhotosMediaLibrary()
    }
}
