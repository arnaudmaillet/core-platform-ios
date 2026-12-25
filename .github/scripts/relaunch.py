#!/usr/bin/env python3
"""Relaunch a CI run that is red only because GitHub never gave it a machine.

GitHub cancels a job that waited too long for a macOS runner ("The job was not
acquired by Runner of type hosted even after multiple attempts"), and the run
ends red with nothing tested. Someone then had to notice and relaunch it: 22 of
68 relaunches waited more than half an hour (#3152).

⚠️ DEVELOP WAITS FOR THE PULL REQUESTS. Both share a few machines, and nobody
waits on develop's run: relaunched at once, it takes them from the pull request
someone wants to merge. So develop's run relaunches only when no other CI run
is going, and every run that ends looks at it again.

THE FULL SUITE DOES NOT WAIT (#3172). It starts at a fixed hour whatever is
going on, and on a busy night there may be no quiet moment at all. Nor does a
merge outdate it: its commit is worth finishing, since the next full suite is a
day away.

`decide` holds the rule; relaunch.yml runs this from develop, never from the
pull request's own copy.
"""

import json
import os
import subprocess
import sys

# A run is relaunched at most four times (the owner's rule), so attempts 1 to 4.
MAX_RELAUNCHES = 4
FULL_SUITE = ("schedule", "workflow_dispatch")
# Jobs that only add up the others' results.
AGGREGATES = {"build-test"}


def never_started(job):
    """GitHub cancelled it before any machine took it."""
    return job["conclusion"] == "cancelled" and not job.get("runner_id") and not job.get("steps")


def decide(run, jobs, latest_sha, others_going=False):
    """(relaunch?, why). `latest_sha` is the branch's or pull request's head,
    `others_going` whether another CI run is queued or in progress."""
    if run["conclusion"] != "failure":
        # A run someone cancelled, or a newer push replaced, ends "cancelled".
        return False, f"the run ended {run['conclusion']}"
    if run["head_sha"] != latest_sha:
        return False, "a newer commit replaced this one"
    red = [j for j in jobs
           if j["name"] not in AGGREGATES and j["conclusion"] not in ("success", "skipped", "neutral")]
    really_red = [j["name"] for j in red if not never_started(j)]
    if really_red:
        return False, "really failed: " + ", ".join(sorted(really_red))
    if not red:
        return False, "no job is missing a machine"
    if run["run_attempt"] > MAX_RELAUNCHES:
        return False, f"already relaunched {MAX_RELAUNCHES} times"
    if run["event"] == "push" and others_going:
        return False, "develop waits until the other runs have finished"
    return True, f"{len(red)} job(s) never got a machine: " + ", ".join(sorted(j["name"] for j in red))


def api(path, *args):
    out = subprocess.run(["gh", "api", *args, path], capture_output=True, text=True, check=True).stdout
    return out


def latest(repo, run):
    """The commit the run's pull request, or develop, stands at now. The full
    suite's own, whatever was merged since."""
    if run["event"] in FULL_SUITE:
        return run["head_sha"]
    if run["event"] == "push":
        return json.loads(api(f"repos/{repo}/commits/{run['head_branch']}"))["sha"]
    # Open pull requests of this branch, from this repository.
    owner = repo.split("/")[0]
    pulls = json.loads(api(f"repos/{repo}/pulls?state=open&head={owner}:{run['head_branch']}"))
    return pulls[0]["head"]["sha"] if pulls else None


def consider(repo, run, others_going):
    """Relaunch `run` if the rule says so, and say what was done."""
    pages = api(f"repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100", "--paginate", "--jq", ".jobs[]")
    jobs = [json.loads(line) for line in pages.splitlines() if line]
    relaunch, why = decide(run, jobs, latest(repo, run), others_going)
    line = (f"Run {run['id']} ({run['head_branch']}), attempt {run['run_attempt']}: "
            f"{'relaunched' if relaunch else 'left as it is'} - {why}")
    print(line)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    if relaunch and os.environ.get("DRY_RUN") != "1":
        api(f"repos/{repo}/actions/runs/{run['id']}/rerun-failed-jobs", "--method", "POST")
    return relaunch


def main():
    repo, run_id = os.environ["GITHUB_REPOSITORY"], int(os.environ["RUN_ID"])
    run = json.loads(api(f"repos/{repo}/actions/runs/{run_id}"))
    runs = json.loads(api(f"repos/{repo}/actions/workflows/ci.yml/runs?per_page=50"))["workflow_runs"]
    going = any(other["status"] != "completed" and other["id"] != run_id for other in runs)
    relaunched = consider(repo, run, going)
    if run["event"] == "push":
        return 0
    # Another run has ended: develop's may have been waiting for it.
    develop = next((other for other in runs if other["event"] == "push"), None)
    if develop and develop["status"] == "completed":
        consider(repo, develop, going or relaunched)
    return 0


if __name__ == "__main__":
    sys.exit(main())
