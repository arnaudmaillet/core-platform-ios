import AVFoundation
import DesignSystem
import LaunchArguments
import MediaPlayback
import UIKit

/// A photo or a video picked to SEND in a message, ready for upload (#681).
public enum PickedSendMedia: Sendable {
    /// The picture at publish size, the camera's look and ratio baked in.
    case photo(UIImage)
    /// The clip exported for upload (H.264 in an MP4), with its still.
    case video(ExportedVideo, poster: UIImage?)
}

/// Where the picked media comes from.
public enum SendMediaSource: Sendable {
    case camera
    case library
}

extension UploadFeatureBuilder {
    /// The upload flow's own library sheet or camera, in SEND mode (#681):
    /// what the viewer picks or captures comes back to `completion`, in the
    /// order it was chosen, instead of going on to the editor and a post.
    ///
    /// The caller dismisses the sheet once `completion` has run; the ✕
    /// dismisses it without calling it.
    public func makeSendMediaPicker(
        _ source: SendMediaSource,
        completion: @escaping @MainActor ([PickedSendMedia]) -> Void
    ) -> UIViewController {
        let root: UIViewController
        // The sheet, once made: a refusal is said on the screen under it.
        weak var sheet: UIViewController?
        // Exports a process that died mid-send left behind (#898).
        UploadMediaFile.sweepOrphans()
        switch source {
        case .library:
            let library = makeSendLibrary()
            root = MediaPickerViewController(library: library, nextTitle: "Send") { chosen in
                Task { @MainActor in
                    let selection = await Self.resolve(chosen, edits: [:], library: library)
                    Self.handBack(selection, from: sheet, to: completion)
                }
            }
        case .camera:
            let draft = PostDraft()
            CaptureFolder.sweepOrphans()
            let captures = CapturedMediaLibrary()
            let camera = CaptureViewController(
                source: makeCaptureSource(),
                folder: draft.captureFolder,
                captures: captures,
                libraryFace: nil,
                makeLibraryPicker: nil
            ) { items, edits in
                // The capture's file lives in the draft's folder: resolved
                // (and a clip exported) before the draft can go.
                Task { @MainActor in
                    let selection = await Self.resolve(items, edits: edits, library: captures)
                    withExtendedLifetime(draft) { Self.handBack(selection, from: sheet, to: completion) }
                }
                return nil
            }
            root = camera
        }
        let navigation = UploadNavigationController(rootViewController: root)
        sheet = navigation
        // Attaching to a thread is a task scoped to it: the picker stays a
        // sheet over the thread. Its camera is the camera, and opens full
        // screen as it does everywhere (#1904, the owner 2026-10-30).
        if root is CaptureViewController {
            navigation.modalPresentationStyle = .fullScreen
        } else {
            navigation.adoptSheet()
            if let sheet = navigation.sheetPresentationController {
                sheet.detents = [.large()]
                sheet.selectedDetentIdentifier = .large
                sheet.prefersGrabberVisible = true
                sheet.delegate = navigation
            }
        }
        return navigation
    }

    /// What was picked, ready to send, and what to tell the viewer of a clip
    /// that was left out.
    struct SendSelection {
        var picked: [PickedSendMedia] = []
        var refusal: String?
    }

    /// Hands the selection to the caller, which takes the sheet down, then says
    /// what was refused on the screen the sheet stood over (#3114): a clip too
    /// long to send must not just be missing.
    private static func handBack(
        _ selection: SendSelection, from sheet: UIViewController?,
        to completion: @MainActor ([PickedSendMedia]) -> Void
    ) {
        let screen = sheet?.presentingViewController
        completion(selection.picked)
        guard let refusal = selection.refusal, let screen else { return }
        Feedback.failure(refusal, from: screen, length: .long)
    }

    /// The items as they are sent: a photo at publish size with its edits
    /// baked, a clip exported for upload with its still. An item that cannot
    /// be read is skipped.
    static func resolve(
        _ items: [MediaLibraryItem], edits: [String: MediaEdits], library: any MediaLibraryReading,
        exporter: VideoExporter = VideoExporter()
    ) async -> SendSelection {
        var selection = SendSelection()
        for item in items {
            let edited = edits[item.id] ?? .untouched
            if item.isVideo {
                guard let file = await library.videoFile(for: item.id) else { continue }
                // Against the file's own length, as the post's publish does.
                let length = (try? await AVURLAsset(url: file).load(.duration).seconds) ?? 0
                let plan = edited.exportPlan(
                    sourceURL: file, fileSeconds: length.isFinite ? length : 0, artwork: nil, includingOverlays: true
                )
                do {
                    let exported = try await exporter.export(plan)
                    let poster = await exporter.posterImage(for: exported)
                    selection.picked.append(.video(exported, poster: poster))
                } catch {
                    selection.refusal = (error as? VideoExportError)?.advice ?? selection.refusal
                }
            } else {
                guard let image = await library.thumbnail(for: item.id, size: sendPixels) else { continue }
                selection.picked.append(.photo(edited.applied(to: image, artwork: nil)))
            }
        }
        return selection
    }

    /// A message's photo is a post's size.
    static let sendPixels = CGSize(width: 1080, height: 1080)

    private func makeSendLibrary() -> any MediaLibraryReading {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let count = LaunchArgument.uploadFakeLibrary.intValue(in: arguments), let fakeLibraryClips {
            return DebugMediaLibrary(count: count, clips: fakeLibraryClips)
        }
        #endif
        return PhotosMediaLibrary()
    }
}
