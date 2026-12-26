import CoreModels
import DesignSystem
import Foundation
import VoiceKit
import VoiceKitUI

/// THE ONE COMPOSER CONTRACT (#2308, the owner, 2026-11-11): a conversation
/// and a post's comments build the same composer (`CommentsInputBar`) from
/// this one value, and declare in it only what genuinely differs between
/// them. Everything else is shared, and no host can make it drift:
///
/// - **the row** (#3160), a bubble, the field with its emote button, a bubble,
///   the post's column after it where a host has one;
/// - **the own bubble**, trailing: the microphone over an empty field, the
///   send over a draft;
/// - **tap to type**, everywhere;
/// - **hold to talk**, wherever `voice` records: the same mic, lock, pause,
///   listen back and send (#2102), with the host's limit;
/// - **the leading bubble**: the avatar where comments are written, "+" and
///   the menu of its attachments in a conversation (`leadingBubble`);
/// - the keyboard ride, the growth with the text and the column staying
///   down, as before.
///
/// BUILT TO GROW: nothing here names a kind of media. A conversation's
/// camera and library are entries in its `attachments`; comments with
/// photos later (#2310) declare the same entries, with no change to the
/// composer. Voice comments (#2309) are `voice` at `.comment`.
public struct ComposerConfiguration {
    /// What the microphone and the empty field's hold record, and so the host's
    /// limit. `.none`: nothing records and nothing promises it (no microphone,
    /// no VoiceOver action).
    public enum Voice: Equatable {
        case none
        /// A voice message: five minutes, on the clock (#2102).
        case message
        /// A voice comment: a minute, in seconds (#2309) — a post's
        /// comments, on the post screens and in the sheet.
        case comment
        /// A voice post's caption: a minute, in seconds (#2209, #2294).
        case post

        /// Whether the field's hold records.
        public var records: Bool { self != .none }

        /// The take's limit.
        @MainActor public var limit: TimeInterval {
            switch self {
            case .none, .message: VoiceRecorder.maximumDuration
            case .comment: Self.commentLimit
            case .post: TextPostVoice.maximumDuration
            }
        }

        /// How the take's time reads: a message on the clock ("0:30"), a
        /// minute-long voice in seconds ("30″", #2294).
        var timerStyle: VoiceView.TimerStyle {
            switch self {
            case .none, .message: .clock
            case .comment, .post: .seconds
            }
        }

        /// The microphone's name, and the field's VoiceOver action.
        var recordActionName: String {
            switch self {
            case .none, .message: "Record voice message"
            case .comment: "Record voice comment"
            case .post: "Record voice post"
            }
        }

        /// A voice comment's minute (#2309, the epic's proposal).
        static let commentLimit: TimeInterval = 60
    }

    /// What the field's emote button opens. Today every
    /// host opens EmoteKit's panel in the keyboard's place — the
    /// conversation's sticker strip left with #2305 — so this has one case;
    /// a host's own panel (stickers) would be one more.
    public enum Emote: Equatable {
        case emotes
    }

    /// The trailing ACTION COLUMN after the row (`SnapActionColumn`'s
    /// coordinates): a post's stake ★, its slot (repost, sound, Share, the
    /// way back) and its actions — whose faces the host still sets as the
    /// post changes (`railFace`, `showsStake`, …) — or none.
    enum Column: Equatable {
        /// No column: the row runs to the bar's end — a conversation, a
        /// post's comments sheet (#2087).
        case none
        /// A post's column, on the post screens.
        case post
    }

    /// The ground the composer stands on (#2913): a page's, or a moving
    /// picture's. Declared, never drawn by the host: over media the row
    /// wears the dark look (`CommentsInputBar.appearance(for:)`) — the same
    /// glass, the same row.
    /// The ground its placeholder's ink is asked by, too (#3136).
    public typealias Ground = PlaceholderInk.Ground

    public var voice: Voice
    /// Whether what is written is a post's caption, the text post's own page
    /// before it is out: the people picked in it leave as mention links
    /// (#3134). A comment's words and a message's stay plain text: the server
    /// reads mentions in captions only.
    public var writesCaption = false
    /// What the composer stands on: a page by default.
    public var ground: Ground = .page
    /// The ORDERED list of what the reader can attach from the row: one row
    /// per entry in the menu of "+" (#3160). The composer only calls an
    /// entry's `action`; what is picked travels as a value the host owns, and
    /// the host sends it — the composer never uploads.
    public var attachments: [ComposerAttachmentSource]
    public var emote: Emote
    var column: Column
    /// Whether the row says who is speaking: comments can be written as any of
    /// the viewer's profiles. A conversation has one voice, and no avatar.
    let namesSpeaker: Bool

    /// Whether the row opens into the block of two lines on the keys, and folds
    /// back as they go (`CommentsInputBar+Block`): a conversation, the comments
    /// sheet. The quick comment's composer opens it itself.
    var opensOnKeys = false

    /// The row's first bubble (`CommentsInputBar+LeadingBubble`).
    enum LeadingBubble: Equatable {
        case avatar
        /// "+", its menu the attachments.
        case attachments
        /// Nothing to say and nothing to attach: no bubble, never an empty
        /// menu.
        case none
    }

    var leadingBubble: LeadingBubble {
        if namesSpeaker { return .avatar }
        return attachments.isEmpty ? .none : .attachments
    }

    init(
        voice: Voice = .none, attachments: [ComposerAttachmentSource] = [], emote: Emote = .emotes, column: Column,
        namesSpeaker: Bool = true
    ) {
        self.voice = voice
        self.namesSpeaker = namesSpeaker
        self.attachments = attachments
        self.emote = emote
        self.column = column
    }

    /// A conversation: its voice (a message, where its driver sends voice)
    /// and its attachments (`[library, camera]`, #3160), no avatar, no column.
    public static func conversation(voice: Voice, attachments: [ComposerAttachmentSource]) -> Self {
        var conversation = Self(voice: voice, attachments: attachments, column: .none, namesSpeaker: false)
        conversation.opensOnKeys = true
        return conversation
    }

    /// A post's comments on the post screens: the avatar, a voice comment
    /// (#2309, a minute), no attachments (#2310 is on hold),
    /// the post's column. A host whose comments can't carry a voice turns
    /// `voice` off (`PostDetailViewController.commentsVoice`).
    public static var comments: Self { Self(voice: .comment, attachments: [], column: .post) }

    /// A post's comments in the comments sheet (#2087): the avatar, the
    /// field and the own bubble — no column — and the same voice comment.
    public static var commentsSheet: Self {
        var sheet = Self(voice: .comment, attachments: [], column: .none)
        sheet.opensOnKeys = true
        return sheet
    }

    /// Whether `other` lays the composer out the same: the same voice,
    /// emote and column, and the same attachment ENTRIES (ids, glyphs,
    /// words) — a list that only changed its actions keeps its menu.
    func laysOutLike(_ other: Self) -> Bool {
        voice == other.voice && emote == other.emote && column == other.column && namesSpeaker == other.namesSpeaker
            && Self.sameEntries(attachments, other.attachments)
    }

    static func sameEntries(_ lhs: [ComposerAttachmentSource], _ rhs: [ComposerAttachmentSource]) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy {
            $0.id == $1.id && $0.symbol == $1.symbol && $0.title == $1.title
        }
    }
}
