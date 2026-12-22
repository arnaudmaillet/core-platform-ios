import Foundation
import MediaPlayback
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import Upload

/// A video that can not be uploaded is refused in words, never dropped (#3114).
@MainActor
struct VideoRefusalTests {
    private let advice = "This video is too long to upload. Trim it to 1 second or less."

    /// A message's clip too long to send is left out, and the viewer told why;
    /// what else was picked still goes.
    @Test func aClipTooLongForAMessageIsNamedAndTheRestIsSent() async throws {
        let clip = try await ShotClip.write()
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent("sent-\(UUID().uuidString).jpg")
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        try #require(picture.jpegData(compressionQuality: 0.9)).write(to: photo)
        defer { [clip, photo].forEach { try? FileManager.default.removeItem(at: $0) } }
        let library = CapturedMediaLibrary()
        let items = [library.register(clip, kind: .video(duration: 2)), library.register(photo, kind: .photo)]

        let selection = await UploadFeatureBuilder.resolve(
            items, edits: [:], library: library, exporter: VideoExporter(largestFile: 1_000)
        )

        #expect(selection.refusal == advice)
        #expect(selection.picked.count == 1, "the photo was dropped with the clip")
        let whole = await UploadFeatureBuilder.resolve(items, edits: [:], library: library)
        #expect(whole.refusal == nil && whole.picked.count == 2, "guard: the clip goes when it fits")
    }

    /// The post's alert says it, and offers no second try that would fail the
    /// same way.
    @Test func thePostsAlertSaysItWithoutOfferingToTryAgain() {
        let alert = NewPostViewController.failureAlert(ComposeError.videoRefused(advice), retry: {})
        #expect(alert.message == advice)
        #expect(alert.actions.map(\.title) == ["OK"])
    }
}
