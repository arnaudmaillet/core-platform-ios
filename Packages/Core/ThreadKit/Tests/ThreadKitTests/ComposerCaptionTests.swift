import Testing
import UIKit
@testable import ThreadKit

/// The bar that writes a text post holds its caption as the server keeps it
/// (#3134); the one that writes a comment or a message, plain text.
@MainActor
struct ComposerCaptionTests {
    private let caption = "With [@ann](profile:prof-9)"

    @Test func aTextPostsMentionsLeaveAsLinks() {
        let bar = CommentsInputBar()
        bar.configuration.writesCaption = true
        var (sent, changes): ([String], [String]) = ([], [])
        bar.onSend = { sent.append($0) }
        bar.onTextChange = { changes.append($0) }

        bar.draftText = caption
        #expect(bar.textView.plainText == "With @ann")
        #expect(bar.draftText == caption)
        #expect(changes == [caption], "the drafts are told the caption, not what it reads like")
        bar.send()
        #expect(sent == [caption])
        #expect(bar.draftText.isEmpty)
    }

    @Test func aCommentIsPlainText() {
        let bar = CommentsInputBar()
        var sent: [String] = []
        bar.onSend = { sent.append($0) }
        bar.draftText = "Hi @ann"
        bar.send()
        #expect(sent == ["Hi @ann"])
    }
}
