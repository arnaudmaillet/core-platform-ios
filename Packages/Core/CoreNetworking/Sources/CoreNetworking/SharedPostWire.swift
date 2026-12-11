import CoreModels
import Foundation
import SwiftProtobuf

/// A shared post on the chat wire (#2718), until the backend's own field
/// lands (core-platform-backend#1003: a message that carries a post,
/// resolved for the reader when it is read).
///
/// ⚠️ THE PROVISIONAL CHANNEL, IN ONE PLACE: ONE length-delimited field the
/// contracts don't declare (`fieldNumber`), as `PostEmbedWire` carries a
/// showcase's card (#2216). Two shapes ride on it:
///
/// - **On `Chat_V1_SendMessageRequest`, the reference** the sender writes:
///   `cpshare://v1/post?id=<post>`.
/// - **On `Chat_V1_MessageView` / `Chat_V1_MessagePreview`, the post resolved
///   for the reader:**
///   `cpshare://v1/media?id=&k=<photo|video|carousel>&c=<cover>&w=&h=&d=<seconds>&n=<pages>` + author,
///   and for a carousel up to nine `g=<p|v>:<still>`, its first pages in
///   order (#2820, the bubble's grid),
///   `cpshare://v1/text?id=&t=<excerpt>&v=<1 voice>&s=<1 showcase>` + author,
///   `cpshare://v1/unavailable?id=` — nothing of the post;
///   the author is `ai=<profile>&ah=<handle>&an=<name>&aa=<avatar>&af=<1 friends>`.
///
/// A client or server that doesn't know the field keeps it as an unknown
/// field. When #1003 lands, `value(in:)` and the two writers read and write
/// the real fields, and this goes.
public enum SharedPostWire {
    /// Far from every declared field and from the other proposals (the
    /// voice's 9 204, the embed's 9 216, a comment's attachment 9 309).
    public static let fieldNumber = 9_420

    /// What the field holds.
    public enum Value: Sendable, Equatable {
        /// The post the sender named, not resolved yet (a send request, or
        /// the mock's store before a read).
        case reference(postID: String)
        /// The post as the reader may see it.
        case resolved(SharedPost)
    }

    /// The shared post `message` carries, if any.
    public static func value(in message: some SwiftProtobuf.Message) -> Value? {
        guard let reference = UnknownFieldWire.string(field: fieldNumber, in: message) else { return nil }
        return decode(reference)
    }

    /// The shared post as the reader sees it. A reference the server never
    /// resolved reads as unavailable: it reveals nothing it wasn't cleared
    /// to show.
    public static func sharedPost(in message: some SwiftProtobuf.Message) -> SharedPost? {
        switch value(in: message) {
        case .resolved(let post): post
        case .reference(let postID): .unavailable(postID: postID)
        case nil: nil
        }
    }

    /// Names `postID` on a send request.
    public static func writeReference<Message: SwiftProtobuf.Message>(_ postID: String, to message: inout Message) {
        UnknownFieldWire.write(encode(.reference(postID: postID)), field: fieldNumber, to: &message)
    }

    /// Adds `post`, resolved for the reader, to a message view or preview.
    public static func write<Message: SwiftProtobuf.Message>(_ post: SharedPost, to message: inout Message) {
        UnknownFieldWire.write(encode(.resolved(post)), field: fieldNumber, to: &message)
    }

    // MARK: - The reference

    static let scheme = "cpshare"

    static func encode(_ value: Value) -> String {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "v1"
        var items: [URLQueryItem] = []
        switch value {
        case .reference(let postID):
            components.path = "/post"
            items = [URLQueryItem(name: "id", value: postID)]
        case .resolved(.unavailable(let postID)):
            components.path = "/unavailable"
            items = [URLQueryItem(name: "id", value: postID)]
        case .resolved(.available(let preview)):
            items = [URLQueryItem(name: "id", value: preview.postID)]
            switch preview.content {
            case .media(let media):
                components.path = "/media"
                items += [
                    URLQueryItem(name: "k", value: media.kind.rawValue),
                    URLQueryItem(name: "c", value: media.coverURL?.absoluteString ?? ""),
                    URLQueryItem(name: "w", value: String(media.pixelWidth)),
                    URLQueryItem(name: "h", value: String(media.pixelHeight)),
                    URLQueryItem(name: "n", value: String(media.pageCount)),
                ]
                if let duration = media.duration { items.append(URLQueryItem(name: "d", value: String(duration))) }
                items += media.pages.map { URLQueryItem(name: "g", value: encodePage($0)) }
            case .text(let text):
                components.path = "/text"
                items += [
                    URLQueryItem(name: "t", value: text.excerpt),
                    URLQueryItem(name: "v", value: text.hasVoice ? "1" : "0"),
                    URLQueryItem(name: "s", value: text.isShowcase ? "1" : "0"),
                ]
                if let length = text.voiceDuration { items.append(URLQueryItem(name: "vd", value: String(length))) }
            }
            if let published = preview.publishedAt {
                items.append(URLQueryItem(name: "p", value: String(published.timeIntervalSince1970)))
            }
            let author = preview.author
            items += [
                URLQueryItem(name: "ai", value: author.profileID.rawValue),
                URLQueryItem(name: "ah", value: author.handle),
                URLQueryItem(name: "an", value: author.displayName),
                URLQueryItem(name: "aa", value: author.avatarURL?.absoluteString ?? ""),
                URLQueryItem(name: "af", value: author.isFriend ? "1" : "0"),
            ]
        }
        components.queryItems = items
        // `+` is a space to some readers: spelled out, so a text keeps it.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.string ?? ""
    }

    static func decode(_ reference: String) -> Value? {
        guard let components = URLComponents(string: reference), components.scheme == scheme,
              components.host == "v1" else { return nil }
        func value(_ name: String) -> String? { components.queryItems?.first { $0.name == name }?.value }
        func url(_ name: String) -> URL? { value(name).flatMap { $0.isEmpty ? nil : URL(string: $0) } }
        guard let postID = value("id"), !postID.isEmpty else { return nil }
        let author: SharedPostPreview.Author? = value("ai").flatMap { id in
            id.isEmpty ? nil : SharedPostPreview.Author(
                profileID: ProfileID(id), handle: value("ah") ?? "", displayName: value("an") ?? "",
                avatarURL: url("aa"), isFriend: value("af") == "1"
            )
        }
        let published = value("p").flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
        switch components.path {
        case "/post":
            return .reference(postID: postID)
        case "/unavailable":
            return .resolved(.unavailable(postID: postID))
        case "/media":
            guard let author, let kind = value("k").flatMap(SharedPostPreview.Media.Kind.init(rawValue:)) else {
                return .resolved(.unavailable(postID: postID))
            }
            let media = SharedPostPreview.Media(
                kind: kind, coverURL: url("c"),
                pixelWidth: value("w").flatMap { Int($0) } ?? 0, pixelHeight: value("h").flatMap { Int($0) } ?? 0,
                duration: value("d").flatMap { TimeInterval($0) }, pageCount: value("n").flatMap { Int($0) } ?? 1,
                pages: (components.queryItems ?? []).filter { $0.name == "g" }.compactMap { $0.value.flatMap(decodePage) }
            )
            return .resolved(.available(SharedPostPreview(
                postID: postID, author: author, content: .media(media), publishedAt: published
            )))
        case "/text":
            guard let author else { return .resolved(.unavailable(postID: postID)) }
            let text = SharedPostPreview.Text(
                excerpt: value("t") ?? "", hasVoice: value("v") == "1", isShowcase: value("s") == "1",
                voiceDuration: value("vd").flatMap(TimeInterval.init)
            )
            return .resolved(.available(SharedPostPreview(
                postID: postID, author: author, content: .text(text), publishedAt: published
            )))
        default:
            // A later shape this build doesn't know: the post reads as
            // unavailable, never as something it isn't.
            return .resolved(.unavailable(postID: postID))
        }
    }

    // MARK: - A carousel's pages (#2820)

    /// `p:<still>` for a photo, `v:<poster>` for a video; the still may be
    /// empty (unknown).
    /// `p:<still>`, `v:<still>`, or `v@<sheet>:<still>` for a video page with
    /// a preview sheet (a sheet id holds no `:`).
    static func encodePage(_ page: SharedPostPreview.Media.Page) -> String {
        let sheet = page.previewSheetID.map { "@" + $0 } ?? ""
        return (page.kind == .video ? "v" : "p") + sheet + ":" + (page.thumbnailURL?.absoluteString ?? "")
    }

    /// A page `encodePage` wrote; anything else is skipped.
    static func decodePage(_ value: String) -> SharedPostPreview.Media.Page? {
        let kind: SharedPostPreview.Media.Page.Kind
        switch value.first {
        case "p": kind = .photo
        case "v": kind = .video
        default: return nil
        }
        guard let colon = value.firstIndex(of: ":") else { return nil }
        let head = value[value.index(after: value.startIndex)..<colon]
        guard head.isEmpty || head.first == "@" else { return nil }
        let sheet = head.isEmpty ? nil : String(head.dropFirst())
        let still = String(value[value.index(after: colon)...])
        return SharedPostPreview.Media.Page(
            kind: kind, thumbnailURL: still.isEmpty ? nil : URL(string: still), previewSheetID: sheet
        )
    }
}
