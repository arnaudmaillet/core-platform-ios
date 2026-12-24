"""What a run tests (#3152). `python3 -m unittest discover .github/scripts/tests`"""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import select_packages as sut  # noqa: E402


def package(name, *deps, tests=True):
    return {"name": name, "has_tests": tests, "deps": set(deps)}


PACKAGES = {
    "Packages/Kit/Models": package("Models"),
    "Packages/Core/Design": package("Design", "Packages/Kit/Models"),
    "Packages/Features/Feed": package("Feed", "Packages/Core/Design"),
    "Packages/Features/Maps": package("Maps", "Packages/Core/Design"),
    "Packages/Interfaces/Link": package("Link", tests=False),
    "Packages/Tools/RepoGuards": package("RepoGuards"),
}
EVERY_LANE = {"Packages/Kit/Models", "Packages/Core/Design", "Packages/Features/Feed", "Packages/Features/Maps"}


class Selection(unittest.TestCase):
    def choose(self, *files, dependents=False):
        chosen, app, _ = sut.choose(PACKAGES, list(files), dependents)
        return chosen, app

    def test_a_pull_request_tests_only_the_package_it_changes(self):
        self.assertEqual(self.choose("Packages/Core/Design/Sources/A.swift"), ({"Packages/Core/Design"}, True))

    def test_the_label_adds_every_dependent_at_any_depth(self):
        self.assertEqual(self.choose("Packages/Kit/Models/Sources/A.swift", dependents=True), (EVERY_LANE, True))

    def test_a_push_to_develop_tests_everything(self):
        chosen, app, _ = sut.choose(PACKAGES, None)
        self.assertEqual((chosen, app), (EVERY_LANE, True))

    def test_an_unknown_path_tests_everything(self):
        self.assertEqual(self.choose("NewFolder/a.swift"), (EVERY_LANE, True))
        self.assertEqual(self.choose("Packages/Nowhere/a.swift"), (EVERY_LANE, True))

    def test_a_change_to_the_pipeline_tests_everything(self):
        self.assertEqual(self.choose(".github/workflows/ci.yml", "Packages/Kit/Models/a.swift"), (EVERY_LANE, True))

    def test_an_app_change_builds_the_app_and_tests_no_package(self):
        self.assertEqual(self.choose("App/AppDelegate.swift"), (set(), True))

    def test_documentation_builds_nothing(self):
        self.assertEqual(self.choose("dev/engineering/NOTES.md"), (set(), False))

    def test_a_package_without_tests_has_no_lane(self):
        self.assertEqual(self.choose("Packages/Interfaces/Link/Sources/A.swift"), (set(), True))

    def test_the_guards_never_take_a_mac(self):
        self.assertEqual(self.choose("Packages/Tools/RepoGuards/Tests/A.swift"), (set(), True))

    def test_the_repositorys_own_manifests_are_read(self):
        found = sut.packages()
        self.assertGreater(len(found), 30)
        self.assertIn("Packages/Core/DesignSystem", found["Packages/Features/Feed"]["deps"])
        self.assertTrue(set(sut.UBUNTU_LANES) <= set(found))


if __name__ == "__main__":
    unittest.main()
