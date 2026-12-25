"""When a run relaunches itself (#3152)."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import relaunch as sut  # noqa: E402


def job(name, conclusion, runner=1, steps=1):
    return {"name": name, "conclusion": conclusion, "runner_id": runner, "steps": [{}] * steps}


PASSED = job("test Feed (hosted)", "success")
STARVED = job("test Chat (hosted)", "cancelled", runner=0, steps=0)
RED = job("test Maps (hosted)", "failure")
TIMED_OUT = job("test Maps (hosted)", "cancelled")
SUM = job("build-test", "failure")


class Relaunch(unittest.TestCase):
    def decide(self, *jobs, conclusion="failure", attempt=1, latest="a", event="pull_request", others=False):
        run = {"conclusion": conclusion, "run_attempt": attempt, "head_sha": "a", "event": event}
        return sut.decide(run, list(jobs), latest, others)[0]

    def test_red_only_for_lack_of_machines_relaunches(self):
        self.assertTrue(self.decide(PASSED, STARVED, SUM))

    def test_a_job_that_really_failed_goes_back_to_its_author(self):
        self.assertFalse(self.decide(PASSED, STARVED, RED, SUM))
        self.assertFalse(self.decide(STARVED, TIMED_OUT, SUM))
        self.assertFalse(self.decide(RED, SUM))

    def test_a_cancelled_run_stays_cancelled(self):
        self.assertFalse(self.decide(STARVED, conclusion="cancelled"))

    def test_an_older_commit_or_a_closed_pull_request_is_left(self):
        self.assertFalse(self.decide(STARVED, SUM, latest="b"))
        self.assertFalse(self.decide(STARVED, SUM, latest=None))

    def test_four_relaunches_and_no_more(self):
        self.assertTrue(self.decide(STARVED, SUM, attempt=4))
        self.assertFalse(self.decide(STARVED, SUM, attempt=5))

    def test_develop_waits_for_the_pull_requests(self):
        self.assertFalse(self.decide(STARVED, SUM, event="push", others=True))
        self.assertTrue(self.decide(STARVED, SUM, event="push"))
        self.assertTrue(self.decide(STARVED, SUM, others=True), "a pull request does not wait")

    def test_the_full_suite_waits_for_nobody(self):
        self.assertTrue(self.decide(STARVED, SUM, event="schedule", others=True))
        self.assertTrue(self.decide(STARVED, SUM, event="workflow_dispatch", others=True))
        self.assertFalse(self.decide(STARVED, RED, SUM, event="schedule"))

    def test_a_merge_does_not_outdate_the_full_suite(self):
        for event in ("schedule", "workflow_dispatch"):
            self.assertEqual(sut.latest("owner/repo", {"event": event, "head_sha": "a", "head_branch": "develop"}), "a")

    def test_a_red_with_nothing_missing_is_left(self):
        self.assertFalse(self.decide(PASSED, SUM))


if __name__ == "__main__":
    unittest.main()
