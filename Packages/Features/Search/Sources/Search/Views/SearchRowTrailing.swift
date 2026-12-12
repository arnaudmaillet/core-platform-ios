import DesignSystem
import LaunchArguments
import UIKit

/// The one trailing button each row of the resting and typing lists carries
/// (`SearchRowDisplayModel.trailingAccessory`): the history's ✕, a person
/// completion's "View on map" (#2713), a query completion's ↖ (#2854).
///
/// Its own type because the ↖ is a small behaviour of its own — the field,
/// the caret, the keyboard and the list — and the screen that hosts it is
/// past its size.
@MainActor
final class SearchRowTrailing {
    private let field: UITextField
    private let list: () -> UIScrollView?
    private let mapAction: SearchMapAction?
    private let forget: (String) -> Void
    private let type: (String) -> Void

    /// - Parameters:
    ///   - forget: drops a history row, by id.
    ///   - type: writes the field and reports it as typed — the typing path,
    ///     its debounce included.
    init(
        field: UITextField, list: @escaping () -> UIScrollView?, mapAction: SearchMapAction?,
        forget: @escaping (String) -> Void, type: @escaping (String) -> Void
    ) {
        self.field = field
        self.list = list
        self.mapAction = mapAction
        self.forget = forget
        self.type = type
    }

    /// `row`'s button; nil when it has none ("View on map" with no map).
    func action(for row: SearchRowDisplayModel, from source: UIViewController) -> PersonRowTrailingAction? {
        switch row.trailingAccessory {
        case .remove:
            .remove(row.rowContent.displayName) { [forget] in forget(row.id) }
        case .viewOnMap(let person):
            mapAction?.trailing(for: person, from: source)
        case .fill:
            fillAction(for: row)
        }
    }

    private func fillAction(for row: SearchRowDisplayModel) -> PersonRowTrailingAction {
        #if DEBUG
        tapForQAIfRequested(row.text)
        #endif
        return .fillSearch(row.text) { [weak self] in self?.fill(row.text) }
    }

    /// ↖ (#2854): the completion in the field to keep typing from — no
    /// trailing space, the caret at the end, the keyboard up. Through the
    /// typing path, so nothing is submitted or remembered and the
    /// completions follow the new text; the list back at its top, where
    /// they land. No haptic: a text edit, like typing.
    func fill(_ text: String) {
        type(text)
        if !field.isFirstResponder { field.becomeFirstResponder() }
        let end = field.endOfDocument
        field.selectedTextRange = field.textRange(from: end, to: end)
        guard let list = list() else { return }
        list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: false)
    }

    #if DEBUG
    /// `-search-fill-completion <seconds>`: the first ↖ drawn is tapped that
    /// long after, the path a finger takes — the simulator injects no touches.
    private var didTapForQA = false

    private func tapForQAIfRequested(_ text: String) {
        guard !didTapForQA, let delay = LaunchArgument.searchFillCompletion.doubleValue() else { return }
        didTapForQA = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.fill(text) }
    }
    #endif
}
