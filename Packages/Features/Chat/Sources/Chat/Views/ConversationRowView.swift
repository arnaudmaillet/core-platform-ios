import ChatInterface
import CoreModels
import DesignSystem
import EmoteKit
import MediaCore
import MediaUI
import UIKit

/// One conversation, as a row — the whole visual definition, in one place.
///
/// ⚠️ **This is the row everywhere it appears.** The inbox list and the search
/// results used to build their own: a hand-laid `UITableViewCell` here, a
/// `UIListContentConfiguration` there. They agreed on the words and nothing
/// else — different fonts by different routes, a time label that was an
/// accessory in one and a column in the other, an avatar host of a different
/// class, and management glyphs that existed on one surface only. Two rows for
/// one thing is two places to fix everything and one place to forget.
///
/// The hosts keep only what is theirs: the table cell keeps the pinned band,
/// because that is its `backgroundView` and spans the accessory strip; the list
/// cell keeps nothing at all.
final class ConversationRowView: UIView {
    /// The face, whole (#2603): the relation is the name's mark; the unread
    /// count is the trailing column's (`unreadPill`, #2049).
    private let avatarView = AvatarView(diameter: MonogramAvatarView.rowDiameter, size: .avatar)
    /// A group's picture over the face's place (#2233): its photo, its
    /// members' faces cut apart, or its initials — the shared component the
    /// thread's pill draws too. A sibling laid over the face rather than
    /// inside it.
    private let groupAvatar = GroupAvatarView()
    /// The glyph a row that is no conversation wears over the face's place
    /// (#3259), made for the first one.
    private var glyphDisc: RowGlyphDisc?
    private var avatarTask: Task<Void, Never>?
    /// The peer this row is currently showing. A reused row can outlive its own
    /// fetch, so the late result is checked against this before it draws —
    /// otherwise a slow avatar lands on whoever the row became.
    private var avatarPeerID: ProfileID?
    /// The name, and the friends mark after it (#2603).
    private let titleLabel = FriendsNameLabel()
    /// What the row says after its name, for its accessibility label.
    private var spokenDetails: [String] = []
    /// The last message's emotes animate (`EmoteLabel` marks plain `text`).
    private let previewLabel = EmoteLabel()
    private let timeLabel = TimeLabel()
    private let mutedIcon = UIImageView(image: AppSymbol.bellSlash.image(role: .mark))
    private let pinnedIcon = UIImageView(image: AppSymbol.bookmark.image(role: .mark))
    /// The unread count, under the time at the row's trailing edge (#2049).
    private let unreadPill = UnreadCountPill()
    /// A channel (#2215): a small megaphone right after its name — on every
    /// channel since #2230, where it marked only the ones the viewer runs.
    private let channelBadge = UIImageView(image: AppSymbol.megaphone.image(role: .mark))
    /// The last message's shared post (#2722): its cover or a text glyph,
    /// before the time.
    private let sharedPostTile = ConversationSharedPostTile()
    /// The words' room for the tile: held only while it shows.
    private var textClearsTile: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Cancels an avatar in flight and clears the face, for a host being reused.
    func prepareForReuse() {
        avatarTask?.cancel()
        avatarTask = nil
        avatarPeerID = nil
        avatarView.setPicture(nil, pipeline: nil)
        groupAvatar.setContent(nil, pipeline: nil)
        // A reused row never wears the previous person's mark.
        titleLabel.setMark(.none, animated: false)
    }

    /// The row draws immediately from `model`; the picture, if there is one,
    /// arrives later through `avatars` and `imagePipeline`.
    ///
    /// ⚠️ **Both are optional and the row is complete without them.** The inbox
    /// is built from `chat.v1`, which carries no pictures at all — the avatar
    /// lives in `profile.v1` — so a list that waited for faces would hold every
    /// row behind a second service. The monogram is not a placeholder here; it
    /// is the rendered state, and the picture is an enhancement that may never
    /// come.
    ///
    /// `mark`: the friends mark after the name (#2049, #2603) — `.none` for
    /// a group, a relation not known yet, or a host with no graph.
    ///
    /// Returns the row's accessibility label, which the host owns.
    @discardableResult
    func configure(
        with model: ConversationDisplayModel,
        imagePipeline: ImagePipeline? = nil,
        avatars: (any PeerAvatarProviding)? = nil,
        mark: PersonRelationMark = .none
    ) -> String {
        avatarView.setMonogram(model.monogram)
        // A group wears its picture (#2233); the face's place stays laid
        // out under it, so nothing moves.
        let isGroup = model.groupAvatar != nil
        groupAvatar.setContent(model.groupAvatar, pipeline: imagePipeline)
        groupAvatar.isHidden = !isGroup
        avatarView.alpha = isGroup ? 0 : 1
        if isGroup {
            // Under the group's picture: nothing to load.
            avatarTask?.cancel()
            avatarTask = nil
            avatarPeerID = nil
            avatarView.setPicture(nil, pipeline: nil)
        } else {
            loadAvatar(for: model, imagePipeline: imagePipeline, avatars: avatars)
        }
        titleLabel.text = model.title
        // A group's name wears no mark.
        titleLabel.setMark(model.peerID == nil ? .none : mark, animated: false)
        channelBadge.isHidden = !model.isChannel
        let preview = model.preview.isEmpty ? "No messages yet" : model.previewLine
        if let voice = Self.voicePreview(model.preview) {
            // A group's voice message keeps its sender (#2214).
            let line = NSMutableAttributedString(string: model.previewSender.map { "\($0): " } ?? "")
            line.append(voice)
            previewLabel.attributedText = line
        } else {
            previewLabel.text = preview
        }
        sharedPostTile.configure(model.sharedPostThumb, pipeline: imagePipeline)
        textClearsTile?.isActive = !sharedPostTile.isHidden
        timeLabel.show(model.lastActivityAt, as: .age)
        mutedIcon.isHidden = !model.isMuted
        applyUnreadStyle(model.isUnread)
        // Unread rows play first in the Messages list's sequence
        // (`AvatarMotionPolicy`: unread first), a group's face included.
        let priority: AvatarMotionPriority = model.isUnread ? .raised : .normal
        avatarView.motionPriority = priority
        groupAvatar.motionPriority = priority
        // The COUNT, not just presence — `chat.v1` still serves no
        // `unread_count`, so this is counted from the history tail the inbox
        // already fetches (`Conversation.unreadCount`). Never at zero.
        // Its ink (#2292): the primary only on a row new since the visit and
        // not muted, grey on every other unread row; the bold stays on all.
        if let ink = model.unreadInk, model.unreadCount > 0 {
            unreadPill.show(count: model.unreadCount, ink: ink)
        } else {
            unreadPill.hide()
        }
        pinnedIcon.isHidden = !model.isPinned

        let states: [String?] = [
            Self.channelWords(model),
            Self.unreadWords(model),
            model.isPinned ? "Pinned" : nil,
            model.isMuted ? "Muted" : nil,
            model.spokenTimeText,
            model.previewLine
        ]
        spokenDetails = states.compactMap(\.self).filter { !$0.isEmpty }
        return spokenLabel
    }

    /// The row's accessibility label: the name — ", friend" after a
    /// friend's (#2603) — then its states, its time and its preview.
    var spokenLabel: String {
        ([titleLabel.spokenName] + spokenDetails).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "Channel", or "Channel, you run it" (#2230); nil for a DM or a group.
    static func channelWords(_ model: ConversationDisplayModel) -> String? {
        guard model.isChannel else { return nil }
        return model.runsChannel ? "Channel, you run it" : "Channel"
    }

    /// "3 new unread" for a count in the primary, "3 unread" for a grey one
    /// (#2292); "Unread" when there is no count; nil when read. "Muted" is
    /// said on its own.
    static func unreadWords(_ model: ConversationDisplayModel) -> String? {
        guard let ink = model.unreadInk else { return nil }
        guard model.unreadCount > 0 else { return "Unread" }
        return ink == .primary ? "\(model.unreadCount) new unread" : "\(model.unreadCount) unread"
    }

    /// The friends mark after the name, faded on screen (#2419, #2603) —
    /// the row draws first and the mark arrives, only the name giving way.
    /// Passive: no follow from a conversation row; it happens on the
    /// profile. Returns the row's new accessibility label.
    @discardableResult
    func setRelationMark(_ mark: PersonRelationMark, animated: Bool) -> String {
        titleLabel.setMark(mark, animated: animated)
        return spokenLabel
    }

    /// The mark on show.
    var relationMark: PersonRelationMark { titleLabel.mark }

    /// The pin glyph alone; the band belongs to the host that has a background.
    func setPinnedIconHidden(_ isHidden: Bool) {
        pinnedIcon.isHidden = isHidden
    }

    /// A voice message's preview — the server's "🎤 Voice message (0:12)" —
    /// with the waveform symbol for the microphone (the owner, 2026-11-07).
    /// A template image: it takes the line's colour and its unread weight
    /// as the words do. Nil for any other preview.
    static func voicePreview(_ preview: String) -> NSAttributedString? {
        let microphone = "🎤 "
        guard preview.hasPrefix(microphone),
              let symbol = AppSymbol.waveform.image(role: .mark, UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .small)) else { return nil }
        let line = NSMutableAttributedString(attachment: NSTextAttachment(image: symbol))
        line.append(NSAttributedString(string: " " + preview.dropFirst(microphone.count)))
        return line
    }

    /// Unread rows carry weight and full-strength colour; read rows recede.
    /// Only the fonts and colours change — nothing moves — so a row switching
    /// state can't shift the rows around it.
    ///
    /// ⚠️ THE NAME IS REGULAR ON A READ ROW, SEMIBOLD WITH UNREAD (#2420, the
    /// owner after Instagram's and TikTok's inboxes): it was `headline`
    /// (semibold) read and bold unread, so the two differed by one step of
    /// weight. The channel's megaphone takes the name's weight.
    private func applyUnreadStyle(_ isUnread: Bool) {
        titleLabel.font = Self.nameFont(isUnread: isUnread)
        previewLabel.font = isUnread
            ? .scaledFont(forTextStyle: .subheadline, weight: .semibold)
            : .appFont(forTextStyle: .subheadline)
        previewLabel.textColor = isUnread ? .label : .secondaryLabel
        timeLabel.textColor = isUnread ? .label : .secondaryLabel
        channelBadge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .caption1)
            .applying(UIImage.SymbolConfiguration(weight: isUnread ? .semibold : .regular))
    }

    /// The name's weight (#2420): regular read, semibold unread — a step
    /// heavier each with Bold Text on, as the app's type scale does.
    static func nameWeight(isUnread: Bool, boldText: Bool = AppTypeScale.boldText) -> UIFont.Weight {
        switch (isUnread, boldText) {
        case (false, false): .regular
        case (true, false), (false, true): .semibold
        case (true, true): .bold
        }
    }

    /// The name at `headline`'s size (the app's scale) and `nameWeight`.
    static func nameFont(isUnread: Bool) -> UIFont {
        .scaledFont(forTextStyle: .headline, weight: nameWeight(isUnread: isUnread))
    }

    /// Resolves the peer's avatar URL, then hands it to the avatar, which
    /// loads and draws it — abandoned if the row has moved on.
    private func loadAvatar(
        for model: ConversationDisplayModel,
        imagePipeline: ImagePipeline?,
        avatars: (any PeerAvatarProviding)?
    ) {
        // The same person again (a snapshot reconfiguring the row): their
        // face, or the lookup for it, is under way or answered.
        if let peerID = model.peerID, peerID == avatarPeerID, avatarTask != nil {
            return
        }
        avatarTask?.cancel()
        avatarTask = nil
        avatarPeerID = model.peerID

        // A group's own photo is already a URL (#2214): no lookup.
        if let photo = model.groupPhotoURL {
            avatarView.setPicture(photo, pipeline: imagePipeline)
            return
        }
        guard let peerID = model.peerID, let avatars, let imagePipeline else {
            avatarView.setPicture(nil, pipeline: nil)
            return
        }
        // The URL lives in profile.v1, a second service: the skeleton holds
        // the face's place meanwhile, never the initials (#1750).
        avatarView.awaitPicture()
        avatarTask = Task { [weak self] in
            let urls = await avatars.avatarURLs(for: [peerID])
            guard let self, !Task.isCancelled, self.avatarPeerID == peerID else { return }
            // No picture: the initials. The finished task stays as the
            // peer's answer: a reconfigure for the same person keeps it,
            // where a fresh lookup flickered pictureless rows' initials.
            self.avatarView.setPicture(urls[peerID], pipeline: imagePipeline)
        }
    }

    private func buildLayout() {
        titleLabel.textColor = .label
        previewLabel.numberOfLines = 1
        timeLabel.setContentHuggingPriority(.required, for: .horizontal)
        // A long line gives way to the age, never the reverse: beside a narrow
        // mark the two were as strong, and the age was cut ("2r" for "2m").
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        for label in [titleLabel, previewLabel, timeLabel] {
            label.adjustsFontForContentSizeCategory = true
        }
        timeLabel.font = .appFont(forTextStyle: .footnote)
        applyUnreadStyle(false)

        // Status glyphs (all hidden by default). BOTH live in the trailing
        // column, under the time — muted used to sit inline after the title,
        // which put the row's two management marks at opposite ends of it and
        // made neither scannable. Together they read as one group.
        for icon in [mutedIcon, pinnedIcon] {
            icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .caption1)
            icon.tintColor = .secondaryLabel
            icon.contentMode = .scaleAspectFit
            icon.isHidden = true
            icon.setContentHuggingPriority(.required, for: .horizontal)
            icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        // The name, then the channel's megaphone right after it (#2215,
        // #2230); the spacer takes what is left, so the badge follows the
        // name, not the column.
        channelBadge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .caption1)
        channelBadge.tintColor = .tintColor
        channelBadge.contentMode = .scaleAspectFit
        channelBadge.isHidden = true
        channelBadge.setContentHuggingPriority(.required, for: .horizontal)
        channelBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
        let titleSpacer = UIView()
        titleSpacer.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        titleSpacer.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        let titleRow = UIStackView(arrangedSubviews: [titleLabel, channelBadge, titleSpacer])
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = Spacing.xs

        let textColumn = UIStackView(arrangedSubviews: [titleRow, previewLabel])
        textColumn.axis = .vertical
        textColumn.spacing = 2

        // `[mute][pin][count]`, in that order, reading toward the row's edge —
        // mute is the quieter statement and sits inboard of the pin, which is
        // the one that also tints the whole row; the count (#2049) takes the
        // trailing edge, under the time's.
        //
        // Center, not firstBaseline: the glyph image views have no baseline.
        let glyphRow = UIStackView(arrangedSubviews: [mutedIcon, pinnedIcon, unreadPill])
        glyphRow.axis = .horizontal
        glyphRow.alignment = .center
        glyphRow.spacing = Spacing.xs

        // ⚠️ THE SECOND LINE KEEPS ITS HEIGHT, pill or not (#2049): at least
        // the pill's, so an unread row and a read one put the time at the
        // same height, and a count arriving moves nothing.
        let secondLine = UIView()
        secondLine.addSubview(glyphRow)
        glyphRow.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            secondLine.heightAnchor.constraint(greaterThanOrEqualToConstant: UnreadCountPill.Metrics.height),
            glyphRow.topAnchor.constraint(greaterThanOrEqualTo: secondLine.topAnchor),
            glyphRow.bottomAnchor.constraint(lessThanOrEqualTo: secondLine.bottomAnchor),
            glyphRow.centerYAnchor.constraint(equalTo: secondLine.centerYAnchor),
            glyphRow.leadingAnchor.constraint(equalTo: secondLine.leadingAnchor),
            glyphRow.trailingAnchor.constraint(equalTo: secondLine.trailingAnchor)
        ])
        let collapse = secondLine.heightAnchor.constraint(equalToConstant: 0)
        collapse.priority = .defaultLow
        collapse.isActive = true

        // Time over the second line, pushed to the row's trailing edge. The
        // stack keeps its width when a glyph hides, so toggling either can
        // never reflow the title/preview column beside it.
        let statusColumn = UIStackView(arrangedSubviews: [timeLabel, secondLine])
        statusColumn.axis = .vertical
        statusColumn.alignment = .trailing
        statusColumn.spacing = Spacing.xs
        statusColumn.setContentHuggingPriority(.required, for: .horizontal)
        statusColumn.setContentCompressionResistancePriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [avatarView, textColumn, statusColumn])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Spacing.md
        // The disc is the tallest thing here — a title over a preview does not
        // clear the 56 pt disc — so it is what the row is padded around, 8 pt
        // above and below at the default size (#2420). Both hosts get
        // this number, which is what makes their heights identical.
        let inset = PersonRowMetrics.verticalInset(
            forContentHeight: MonogramAvatarView.rowDiameter
        )
        row.pin(to: self, insets: NSDirectionalEdgeInsets(
            top: inset, leading: Spacing.lg, bottom: inset, trailing: Spacing.lg
        ))
        placeSharedPostTile(beside: textColumn, before: timeLabel, and: secondLine, in: row)
        groupAvatar.isHidden = true
        // The row is the element: it says the group's name.
        groupAvatar.isAccessibilityElement = false
        groupAvatar.constrain(in: self) { _ in
            groupAvatar.leadingAnchor.constraint(equalTo: avatarView.leadingAnchor)
            groupAvatar.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor)
            groupAvatar.topAnchor.constraint(equalTo: avatarView.topAnchor)
            groupAvatar.bottomAnchor.constraint(equalTo: avatarView.bottomAnchor)
        }
    }
}

extension ConversationRowView {
    /// The inbox's leading entry (#3259), on the same lines and the same
    /// pitch: a glyph for a face, and a dot where a conversation has its count.
    /// Returns the row's accessibility label.
    @discardableResult
    func configure(with entry: InboxLeadingEntry) -> String {
        let disc = glyphDisc ?? makeGlyphDisc()
        disc.glyph = entry.glyph
        avatarView.alpha = 0
        titleLabel.text = entry.title
        previewLabel.text = entry.line
        timeLabel.show(entry.date, as: .age)
        applyUnreadStyle(entry.isUnread)
        if entry.isUnread { unreadPill.show(count: nil) } else { unreadPill.hide() }
        spokenDetails = [
            entry.line,
            entry.date.map { TimeText.spoken($0, as: .age) },
            entry.isUnread ? "new" : nil
        ].compactMap(\.self).filter { !$0.isEmpty }
        return spokenLabel
    }

    private func makeGlyphDisc() -> RowGlyphDisc {
        let disc = RowGlyphDisc(textStyle: .title2)
        disc.constrain(in: self) { _ in
            disc.centerXAnchor.constraint(equalTo: avatarView.centerXAnchor)
            disc.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor)
        }
        glyphDisc = disc
        return disc
    }

    /// A shared post's tile (#2722): at the row's trailing end, just before
    /// the time and the marks under it. Not in the row's stack: the status
    /// column takes the row's spare width there, so the tile would follow
    /// the words, and widening the words instead loses the friends mark.
    /// The words give it room only while it shows: a row without one lays
    /// out as ever.
    private func placeSharedPostTile(
        beside text: UIView, before time: UIView, and marks: UIView, in row: UIView
    ) {
        addSubview(sharedPostTile)
        sharedPostTile.translatesAutoresizingMaskIntoConstraints = false
        // Against the time, unless the marks reach further in; above the
        // words' compression (750), so a long name truncates rather than
        // pushing the tile away.
        let hugsTime = sharedPostTile.trailingAnchor.constraint(equalTo: time.leadingAnchor, constant: -Spacing.md)
        hugsTime.priority = .defaultHigh + 1
        textClearsTile = text.trailingAnchor.constraint(
            lessThanOrEqualTo: sharedPostTile.leadingAnchor, constant: -Spacing.md
        )
        NSLayoutConstraint.activate([
            sharedPostTile.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            sharedPostTile.trailingAnchor.constraint(lessThanOrEqualTo: time.leadingAnchor, constant: -Spacing.md),
            sharedPostTile.trailingAnchor.constraint(lessThanOrEqualTo: marks.leadingAnchor, constant: -Spacing.md),
            hugsTime
        ])
    }
}

#if DEBUG
extension ConversationRowView {
    /// The count's pill. Tests.
    var debugUnreadPill: UnreadCountPill? { unreadPill }
    /// The time. Tests.
    var debugTimeLabel: UILabel { timeLabel }
    /// The muted and pinned glyphs on show. Tests.
    var debugGlyphs: [UIImageView] { [mutedIcon, pinnedIcon].filter { !$0.isHidden } }
    /// The name, with its mark (#2603). Tests.
    var debugTitleLabel: FriendsNameLabel { titleLabel }
    /// The face's rank in the Messages list's sequence (#2454). Tests.
    var debugFacePriority: AvatarMotionPriority { avatarView.motionPriority }
    /// Whether anything is drawn on the face: never (#2603). Tests.
    var debugFaceIsMarked: Bool { avatarView.layer.mask != nil }
    /// The members' faces stacked, while a photoless group shows them. Tests.
    var debugStackedFaceCount: Int { groupAvatar.isHidden ? 0 : groupAvatar.drawnFaceCount }
    /// The group's picture, while the row shows a group (#2233). Tests.
    var debugGroupAvatar: GroupAvatarView? { groupAvatar.isHidden ? nil : groupAvatar }
    /// The preview line. Tests.
    var debugPreviewText: String? { previewLabel.attributedText?.string ?? previewLabel.text }
    /// The shared post's tile: "cover", "text", or nil when hidden (#2722). Tests.
    var debugSharedPostTile: String? { sharedPostTile.debugShows }
    /// Whether the channel's megaphone shows (#2215, #2230). Tests.
    var debugShowsChannelBadge: Bool { !channelBadge.isHidden }
    /// The name's font. Tests.
    var debugTitleFont: UIFont { titleLabel.font }
    /// Whether the row wears the unread treatment — the semibold name, the
    /// full-strength preview and time — which every unread row keeps,
    /// whatever its count's ink (#2292). Tests.
    var debugWearsUnreadStyle: Bool {
        titleLabel.font.fontName == Self.nameFont(isUnread: true).fontName
            && previewLabel.textColor == .label && timeLabel.textColor == .label
    }
}
#endif
