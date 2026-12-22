#if DEBUG
import CoreModels
import Foundation
import LaunchArguments
import UIKit

/// `-post-place <lat,lng[,name]>`: the author picked that place.
/// `-post-place-level <level>`: then that level (`PostPlacePrecision`).
/// `-post-place-ceiling <city|ghost>`: the profile's Location Sharing is that
/// (a minor is `-mock-birthdate`'s).
/// `-post-place-sheet`: then the "On the map" sheet opens. The simulator can
/// neither tap a row nor say where it is without a location of its own.
extension PostPlaceChooser {
    static func scripted(_ rules: PostPlaceRules) -> PostPlaceRules {
        guard let ceiling = LaunchArgument.postPlaceCeiling.value() else { return rules }
        return PostPlaceRules(
            isMinor: rules.isMinor, isCityLevel: ceiling == "city", isGhost: ceiling == "ghost",
            serverKeepsLevels: rules.serverKeepsLevels
        )
    }

    func runScript() {
        if let words = LaunchArgument.postPlace.value()?.split(separator: ",", maxSplits: 2).map(String.init),
           words.count >= 2, let latitude = Double(words[0]), let longitude = Double(words[1]) {
            pick(PostPlace(name: words.count > 2 ? words[2] : nil, latitude: latitude, longitude: longitude))
        }
        let level = LaunchArgument.postPlaceLevel.value().flatMap(PostPlacePrecision.init(rawValue:))
        Task { [weak self] in
            if let level { await self?.choose(level) }
            guard LaunchArgument.postPlaceSheet.isPassed() else { return }
            // Once the screen under it has landed.
            try? await Task.sleep(for: .seconds(1.5))
            self?.openSheet()
        }
    }
}
#endif
