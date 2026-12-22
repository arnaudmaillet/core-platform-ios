import CoreModels
import MediaCore
import UIKit

/// Builds the "Edit post" sheet (#3109) for the router's `.editPost`.
@MainActor
public struct EditPostAssembly {
    private let editor: any PostCaptionEditing
    private let imagePipeline: ImagePipeline
    private let onSaved: (ProfileID) -> Void

    /// - Parameter onSaved: a post of that profile changed: what the device
    ///   keeps of its gallery still has the old words.
    public init(
        editor: any PostCaptionEditing, imagePipeline: ImagePipeline, onSaved: @escaping (ProfileID) -> Void
    ) {
        self.editor = editor
        self.imagePipeline = imagePipeline
        self.onSaved = onSaved
    }

    /// The sheet on `id`, in a stack of its own, to present.
    public func makeEditor(for id: PostID) -> UIViewController {
        let editor = EditPostViewController(
            postID: id, editor: editor, imagePipeline: imagePipeline, onSaved: onSaved
        )
        let navigation = UINavigationController(rootViewController: editor)
        navigation.modalPresentationStyle = .pageSheet
        navigation.presentationController?.delegate = editor
        return navigation
    }
}
