import UIKit

// The crown's satellites as VoiceOver actions on the heard face (#2990,
// `MapCrownSpeech`): one per satellite drawn, N to NW; activating one steps
// there as the swipe toward its way does, and says the new heard post.

extension MapboxCanvas {
    /// The custom actions face `id` wears for its crown: none unless it is
    /// the heard face with satellites drawn round it, the map snapped.
    func crownAccessibilityActions(for id: String) -> [UIAccessibilityCustomAction] {
        guard !snappedIsFree, let crown = snappedSatellites, crown.heard == id else { return [] }
        let actions = MapCrownSpeech.actions(in: crown) { [weak self] face in self?.spokenAuthor(of: face) ?? "" }
        return actions.map { action in
            UIAccessibilityCustomAction(name: action.name) { [weak self] _ in
                self?.stepToSatellite(action.id) ?? false
            }
        }
    }

    /// A crown action: the step to satellite `id`, as the swipe's, then the
    /// new heard post said. False: it is no satellite any more.
    func stepToSatellite(_ id: String) -> Bool {
        guard snappedNav.stepToSatellite(id), let marker = store.entry(id)?.marker else { return false }
        let words = faceWords?(marker, true)
            ?? MapFacesAccessibility.label(MapboxAccessibilitySpec.markerLabel(for: marker), isHeard: true)
        UIAccessibility.post(notification: .announcement, argument: words)
        return true
    }

    /// Who posted face `id`'s post, as an action names it: its author's
    /// first name, else its marker's words.
    private func spokenAuthor(of id: String) -> String {
        guard let marker = store.entry(id)?.marker else { return "" }
        return faceAuthor?(marker) ?? MapboxAccessibilitySpec.markerLabel(for: marker)
    }
}
