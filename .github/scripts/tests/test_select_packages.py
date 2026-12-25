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

    def test_a_merge_tests_no_package_and_builds_the_app(self):
        chosen, app, _ = sut.choose(PACKAGES, None, merged=True)
        self.assertEqual((chosen, app), (set(), True))

    def test_the_full_suite_tests_everything(self):
        chosen, app, _ = sut.choose(PACKAGES, None)
        self.assertEqual((chosen, app), (EVERY_LANE, True))

    def test_an_unknown_path_tests_everything(self):
        self.assertEqual(self.choose("NewFolder/a.swift"), (EVERY_LANE, True))
        self.assertEqual(self.choose("Packages/Nowhere/a.swift"), (EVERY_LANE, True))

    def test_a_change_to_the_pipeline_tests_everything(self):
        self.assertEqual(self.choose(".github/workflows/ci.yml", "Packages/Kit/Models/a.swift"), (EVERY_LANE, True))

    def test_a_script_run_by_hand_tests_no_package(self):
        self.assertEqual(self.choose("Scripts/upload-sink.py"), (set(), True))
        self.assertEqual(self.choose("Scripts/a-new-one.py", "Packages/Kit/Models/a.swift"), ({"Packages/Kit/Models"}, True))

    def test_the_script_that_writes_the_contracts_tests_everything(self):
        self.assertEqual(self.choose("Scripts/generate-contracts.sh"), (EVERY_LANE, True))
        self.assertTrue(os.path.isfile(os.path.join(sut.ROOT, "Scripts/generate-contracts.sh")), "it moved")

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


class Packs(unittest.TestCase):
    """The jobs of the repository's own packages (#3172)."""

    def setUp(self):
        self.packages = sut.packages()
        self.every, _, _ = sut.choose(self.packages, None)

    def test_the_full_suite_takes_eight_jobs_at_most(self):
        mac, hosted = sut.entries(self.packages, self.every, hosted_only=True)
        self.assertEqual(mac, [])
        self.assertLessEqual(len(hosted), 8)

    def test_every_package_is_tested_exactly_once(self):
        for options in ({"hosted_only": True}, {"mac_only": True}, {}):
            jobs = [job for side in sut.entries(self.packages, self.every, **options) for job in side]
            fields = " ".join(job["lanes"] for job in jobs).split()
            runs = list(zip(fields[::3], fields[2::3]))
            self.assertEqual(sorted(d for d, run in runs if run in ("-", "1/2")), sorted(self.every))
            self.assertEqual(
                sorted(r for r in runs if r[1] not in ("-", "1/2")),
                [("Packages/Core/MediaPlayback", "0"), ("Packages/Features/Feed", "2/2")]
            )
            self.assertTrue(all(self.packages[d]["name"] == n for d, n in zip(fields[::3], fields[1::3])))

    def test_the_second_media_playback_run_follows_the_first(self):
        lanes = sut.entries(self.packages, {"Packages/Core/MediaPlayback"}, hosted_only=True)[1][0]["lanes"]
        d = "Packages/Core/MediaPlayback"
        self.assertEqual(lanes, f"{d} MediaPlayback - {d} MediaPlayback 0")

    def test_feed_tests_in_halves_on_one_build(self):
        d = "Packages/Features/Feed"
        self.assertEqual(sut.lanes("Feed", d), f"{d} Feed 1/2 {d} Feed 2/2")

    def test_the_longest_packages_never_share_a_job(self):
        self.assertEqual(len(sut.pack(["Feed", "Maps", "MediaPlayback"])), 3)
        self.assertEqual(len(sut.pack(["Maps", "MediaPlayback"])), 2, "they would fit in one")

    def test_small_packages_share_one_job(self):
        self.assertEqual(len(sut.pack(["CoreModels", "CoreStorage", "Unmeasured"])), 1)
        self.assertEqual(sut.pack([]), [])

    def test_a_pack_stays_under_its_limit(self):
        names = [self.packages[d]["name"] for d in self.every]
        for job in sut.pack(names):
            minutes = sum(sut.LANE_MINUTES.get(n, sut.DEFAULT_LANE_MINUTES) for n in job)
            self.assertTrue(len(job) == 1 or minutes <= sut.PACK_MINUTES, job)


if __name__ == "__main__":
    unittest.main()
