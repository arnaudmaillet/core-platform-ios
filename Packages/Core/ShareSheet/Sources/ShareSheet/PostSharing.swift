import CoreModels
import Foundation

/// A post's send in place (#2719): the people and the groups a post can go
/// to, and the send itself — one message with the post, then the note,
/// in each conversation (#2718). Provided by Messages; nil keeps the old
/// single tap that opens a draft with the link.
public protocol PostSharing: ShareTargeting {
    /// Sends `post` to every target, the note after it. Returns the targets
    /// it couldn't reach, in their order: empty when all went.
    func send(_ post: SharedPost, note: String?, to targets: [ShareTarget]) async -> [ShareTarget]
}

/// What a send's toast says (#2719): who got it, or who didn't.
public enum ShareSendWording {
    /// "Sent to Lena", "Sent to Lena and Tom", "Sent to 3 people".
    public static func sent(to targets: [ShareTarget]) -> String {
        "Sent to \(names(targets))"
    }

    /// "Couldn't send to Tom", "… to Tom and Mia", "… to 3 people".
    public static func failed(to targets: [ShareTarget]) -> String {
        "Couldn't send to \(names(targets))"
    }

    /// The Send button: "Send", then "Send (2)" with several.
    public static func sendTitle(count: Int) -> String {
        count > 1 ? "Send (\(count))" : "Send"
    }

    /// A person by their first name, a group by its name.
    static func name(_ target: ShareTarget) -> String {
        guard !target.isGroup else { return target.displayName }
        let first = target.displayName.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? target.handle : first
    }

    private static func names(_ targets: [ShareTarget]) -> String {
        switch targets.count {
        case 1: name(targets[0])
        case 2: "\(name(targets[0])) and \(name(targets[1]))"
        default: "\(targets.count) people"
        }
    }
}
