import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// A person in the followers / following / friends lists (and Settings'
/// contacts): the app's shared person row, with the viewer's standing in its
/// one trailing slot (#2902). The row's metrics are the shared row's; this
/// only says what the row shows.
public extension PersonListCell {
    /// `row`'s person, their picture, and the viewer's decision on the
    /// trailing edge; `onAction` fires on its tap.
    func configure(
        with row: ProfileRelationshipsViewModel.Row, imagePipeline: ImagePipeline?,
        onAction: @escaping () -> Void
    ) {
        configure(
            with: PersonRowContent(
                displayName: row.displayName, handle: row.handle, monogram: row.monogram,
                isVerified: row.isVerified, nameNote: row.isViewer ? "Me" : nil
            ),
            trailing: RelationshipRowButton.trailing(for: row, onAction: onAction)
        )
        avatar.setPicture(row.avatarURL, pipeline: imagePipeline)
    }
}

/// The relationship lists' button: its title and ground for each standing,
/// and its VoiceOver label. Package for tests.
package enum RelationshipRowButton {
    /// Every title the button can show: the slot is as wide as the longest.
    static let titles = [
        ProfileRelationshipsViewModel.RowAction.follow, .followBack, .following, .requested
    ].compactMap { state(for: $0)?.title }

    /// The row's trailing slot: the button, or nothing for a row the viewer
    /// cannot act on (themselves).
    static func trailing(
        for row: ProfileRelationshipsViewModel.Row, onAction: @escaping () -> Void
    ) -> PersonRowTrailing {
        guard let state = state(for: row.action) else { return .none }
        return .relationship(PersonRowRelationship(
            person: row.id.rawValue, title: state.title, isSelected: state.selected,
            accessibilityLabel: actionLabel(for: row), titles: titles, handler: onAction
        ))
    }

    /// An invitation (Follow, Follow Back) is the row action's own ground
    /// (tinted, #2231), a fact (Following, Requested) the selected, quiet one
    /// — as the inbox's Requests and Suggestions rows.
    package static func state(
        for action: ProfileRelationshipsViewModel.RowAction
    ) -> (title: String, selected: Bool)? {
        switch action {
        case .inert: nil
        case .follow: ("Follow", false)
        case .followBack: ("Follow Back", false)
        case .following: ("Following", true)
        case .requested: ("Requested", true)
        }
    }

    /// The button's own label names the person: the row and the button are
    /// separate elements, so "Follow" alone would be ambiguous in a list of
    /// forty.
    private static func actionLabel(for row: ProfileRelationshipsViewModel.Row) -> String? {
        switch row.action {
        case .inert: nil
        case .follow: "Follow \(row.displayName)"
        case .following: "Unfollow \(row.displayName)"
        case .followBack: "Follow \(row.displayName) back"
        case .requested: "Withdraw your request to \(row.displayName)"
        }
    }
}
