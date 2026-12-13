import HeroPage
import UIKit

extension ProfileViewController {
    /// ✎ in the banner's corner (#2914) on the viewer's own profile — the
    /// pages the bar's own ⋯ marks as such (`ProfileNavigationBarComposer.isOwn`);
    /// someone else's corner stays empty. It pushes the editor the bar's ✎
    /// pushed (`pushEditProfile`).
    func installEditCorner() {
        guard navigationBarComposer.isOwn else { return }
        let edit = ProfileEditCornerButton { [weak self] in self?.pushEditProfile() }
        headerView.setTrailingCornerAccessory(edit, side: ProfileEditCornerButton.side)
    }

    #if DEBUG
    /// ✎ in the banner's corner, if this page shows one. Tests.
    var debugEditCorner: ProfileEditCornerButton? {
        headerView.trailingCornerAccessory as? ProfileEditCornerButton
    }
    #endif
}
