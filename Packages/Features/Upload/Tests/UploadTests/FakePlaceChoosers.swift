import CoreModels
import MapsInterface
import UIKit

/// The map's "On the map" row, stood in for (#3102): a chooser says what the
/// test sets, and remembers what it was started with.
@MainActor
final class FakePlaceChoosers: PostPlaceChooserBuilding {
    final class Chooser: PostPlaceChoosing {
        let subject: PostPlaceSubject
        private(set) var choice: PostPlaceChoice
        var onChange: ((PostPlaceChoice) -> Void)?
        let row = UIView()
        private(set) var postChanges = 0
        private(set) var published = 0

        init(subject: PostPlaceSubject, choice: PostPlaceChoice?, devicePlace: PostPlace?) {
            self.subject = subject
            self.choice = choice ?? PostPlaceChoice(place: subject.mediaPlace() ?? devicePlace)
        }

        func makeRow(over host: UIViewController) -> UIView { row }
        func makeCompactRow(over host: UIViewController) -> UIView { row }
        func restore(_ choice: PostPlaceChoice?) { self.choice = choice ?? PostPlaceChoice() }
        func postDidChange() { postChanges += 1 }
        func choiceToPublish() -> PostPlaceChoice {
            published += 1
            return choice
        }

        /// The author chose in the sheet.
        func choose(_ choice: PostPlaceChoice) {
            self.choice = choice
            onChange?(choice)
        }
    }

    private(set) var made: [Chooser] = []
    var devicePlace: PostPlace?

    func makeChooser(for subject: PostPlaceSubject, startingAt choice: PostPlaceChoice?) -> any PostPlaceChoosing {
        let chooser = Chooser(subject: subject, choice: choice, devicePlace: devicePlace)
        made.append(chooser)
        return chooser
    }
}
