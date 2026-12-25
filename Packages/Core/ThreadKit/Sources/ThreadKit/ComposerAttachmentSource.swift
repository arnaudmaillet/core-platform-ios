import UIKit

/// Something the reader can attach from the composer's input row (#2305): an
/// entry in the ORDERED LIST a host declares in its composer contract
/// (`ComposerConfiguration.attachments`, #2308), never a kind of media the
/// composer knows.
///
/// A conversation declares `[library, camera]` (#3160); a post's comments
/// declare none (#2310 is on hold). The composer draws them as the rows of ONE
/// menu, "+" in the leading bubble, in the list's order. What a row does — open
/// the camera, the library, later a GIF picker — is the host's: the composer
/// only calls `action`, and never uploads anything itself. A new source is one
/// more entry, with no change to the composer.
public struct ComposerAttachmentSource {
    /// Stable, by function ("conversation.camera"): the row's identifier, and
    /// what tells a list that only changed its
    /// actions from one that changed its entries.
    public let id: String
    /// The symbol the row wears.
    public let symbol: String
    /// The row's words ("Camera").
    public let title: String
    /// The tap: the host's.
    public let action: @MainActor () -> Void

    public init(id: String, symbol: String, title: String, action: @escaping @MainActor () -> Void) {
        self.id = id
        self.symbol = symbol
        self.title = title
        self.action = action
    }
}
