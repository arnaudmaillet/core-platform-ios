import EmoteKit

extension CommentsInputBar {
    /// What the field holds, as its host sends and keeps it: a post's caption
    /// while the bar writes one, its picked people as the server's mention
    /// links (#3134); the plain text of a comment or a message otherwise.
    var written: String {
        get { configuration.writesCaption ? emotes.caption : textView.plainText }
        set {
            guard configuration.writesCaption else { return textView.plainText = newValue }
            emotes.show(caption: newValue)
        }
    }
}
