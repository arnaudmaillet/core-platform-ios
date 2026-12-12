import LocalStore

/// Who the people answers a Search screen holds were read for (#2853), so a
/// viewer change can tell a real change from a late notice about the viewer
/// it already read for.
///
/// ⚠️ Under `-mock-auto-login` the startup sign-in reaches the viewer session
/// as a guest → member change, and the app publishes it ~2 s late, once every
/// per-viewer repository has reset (`AppContainer.observeViewerTransitions`):
/// after the screen already read "Following" for that very member. Wiping on
/// that notice blanked the row until a re-read, which could say nothing.
///
/// - The viewer is the device store's (`LocalStoreViewer`), as asked when the
///   read left. Answers read for two different people are never tagged as
///   one: the tag is dropped, and the next change clears.
/// - A profile switch is announced before its viewer change
///   (`ViewerEvents.onActiveProfileChange`), while the store may still name
///   the previous profile: it drops the tag at once.
/// - Another account, a sign-out or a sign-in as someone else: not the same
///   person (`LocalStoreViewer.isSamePerson`), so the answers go.
struct SearchAnswersViewer: Equatable {
    private(set) var viewer: LocalStoreViewer?

    /// A read asked as `writer` landed on a screen that held answers already
    /// (`hadAnswers`) or none.
    mutating func read(as writer: LocalStoreViewer?, hadAnswers: Bool) {
        guard let writer else {
            viewer = nil
            return
        }
        let joins = !hadAnswers || viewer.map { $0.isSamePerson(as: writer) } ?? false
        viewer = joins ? writer : nil
    }

    /// The active profile switched: what was read is the previous profile's.
    mutating func profileSwitched() {
        viewer = nil
    }

    /// Whether answers read for `viewer` still hold for whoever is here `now`.
    func holds(for now: LocalStoreViewer?) -> Bool {
        guard let viewer, let now else { return false }
        return viewer.isSamePerson(as: now)
    }
}
