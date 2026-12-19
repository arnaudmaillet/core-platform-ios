import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Maps

/// VoiceOver on free navigation (#3037): every face the map draws is an
/// element, activating one opens it — the tap's path — and moving through
/// the faces is VoiceOver's own swipe. Nothing speaks of a step or a
/// satellite: there are none.
@MainActor
struct MapFacesVoiceOverTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)

    /// A field of posts laid out and drawn, each face with its picture.
    func drawnSlots() -> [MapFaceSlot] {
        let candidates = PlacementFixtures.field(
            count: 120, centre: PlacementFixtures.paris, spread: 20_000, seed: 3037
        )
        var model = MapFacesModel()
        for (number, candidate) in candidates.enumerated() {
            model.upsert(
                id: candidate.id, coordinate: candidate.anchor.coordinate, priority: candidate.priority,
                isLocked: false
            )
            model.setPicture(cell: UInt32(number), for: candidate.id, at: 0)
        }
        model.apply(PlacementEngine.layout(camera.snapshot(PlacementIndex(candidates))), at: 0)
        model.step(at: 10)
        let projection = camera.projection
        return model.slots(project: { anchor in
            projection.screenPoint(MapPoint(
                x: anchor.mercator.x * WebMercator.worldSide, y: anchor.mercator.y * WebMercator.worldSide
            ))
        })
    }

    @Test func everyVisibleFaceIsAnElementThatOpensOnActivation() throws {
        let slots = drawnSlots()
        let faces = slots.filter { !$0.isDot }.map(\.id)
        try #require(faces.count >= 10, "a field with faces drawn: \(faces.count)")
        let items = MapFacesAccessibility.items(slots: slots) { id in
            let label = MapFacesAccessibility.spokenLabel(
                name: "Léa", relation: .friend, age: "2 hours ago", kind: .photo, place: "Belleville",
                isNew: false, isHeard: id == faces.first
            )
            return (label, nil, nil)
        }
        var opened: [String] = []
        let container = UIView()
        let elements = items.compactMap { item -> MapboxAccessibilityElement? in
            guard case .marker(let id) = item.target else { return nil }
            return MapboxAccessibilityElement(container: container, item: item) {
                opened.append(id)
                return true
            }
        }
        #expect(Set(elements.map { element -> String in
            guard case .marker(let id) = element.target else { return "" }
            return id
        }) == Set(faces), "one element per visible face")
        for element in elements {
            #expect(element.accessibilityActivate(), "activating it is the tap")
            #expect(element.accessibilityTraits.contains(.button))
            #expect((element.accessibilityCustomActions ?? []).isEmpty, "no action of a step")
        }
        #expect(opened.count == faces.count && Set(opened) == Set(faces), "each opens its own face")
        let spoken = items.flatMap { [$0.label, $0.hint ?? "", $0.value ?? ""] }.joined(separator: " ").lowercased()
        for word in ["step", "satellite", "swipe", "slide"] {
            #expect(!spoken.contains(word), "nothing speaks of a \(word)")
        }
    }
}
