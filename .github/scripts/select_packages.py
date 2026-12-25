#!/usr/bin/env python3
"""Choose which package test lanes a run needs.

A PULL REQUEST TESTS THE PACKAGES IT CHANGES, AND NOTHING ELSE (#3152). It used
to test every package that depends on them too, at any depth: 19 Mac jobs for
the median pull request, 217 minutes of machine, and about three hours to go
green on the five macOS runners GitHub gives. Replayed on 83 runs, the changed
packages alone take 4 jobs and 51 minutes.

What this gives up, on the owner's decision: a change that breaks a package
depending on it is found by develop's full suite, once a day (#3172). Three
things bound it. `build app` compiles every package in every pull request and
on every merge, so only a test can break unseen. The full suite runs every
package. And anything the mapping does not recognise selects everything, so a
new top-level directory fails safe rather than silently testing nothing.

A pull request that wants the packages depending on its own (a change to a
shared contract, say) asks for them with the label `ci: test dependents`, set
before the push: the closure is computed from the manifests, where
`Package.swift` declares its local dependencies as
`.package(path: "../../Kit/CoreModels")`.
"""

import json
import math
import os
import re
import subprocess
import sys

ROOT = subprocess.run(
    ["git", "rev-parse", "--show-toplevel"],
    capture_output=True, text=True, check=True,
).stdout.strip()

# Paths that select no package. Nothing in the packages depends on the app or on
# the documentation. A script in `Scripts/` is run by hand: the app's build calls
# none, and the files one produces are in the packages, which select those
# packages. One script, new in the publishing batch, once made that pull request
# test all 25 jobs (#3172).
APP_ONLY = ("App/", "UITests/", "core-platform-ios.xcodeproj/", "dev/", "Scripts/")
# Paths that select everything, looked at first: the CI definition itself, and
# the tooling that generates sources into the packages.
EVERYTHING = (".github/", "Scripts/generate-contracts.sh", "buf.gen.yaml")

# Median minutes per package on a hosted runner, build and tests, without the
# job's own start: the logs of 411 jobs, 2026-12-22 to 12-25 (#3172). They only
# balance the packs below, so a stale number costs a little time and never a
# test. A package missing here counts as an average one. Refresh them when the
# packs drift apart.
LANE_MINUTES = {
    "Feed": 19.0, "Upload": 14.1, "Maps": 13.9,
    "MediaPlayback": 13.0,  # its tests run twice on one build
    "Chat": 10.5, "Profile": 9.4, "Search": 9.3, "DesignSystem": 8.9,
    "Settings": 8.4, "ProfileData": 7.5, "PostGrid": 7.1, "EmoteKit": 7.0,
    "Place": 6.9, "MediaCore": 6.9, "ThreadKit": 6.6, "DebugTools": 6.3,
    "Wallet": 6.2, "Notifications": 5.7, "Auth": 5.4, "CoreNavigation": 5.2,
    "CoreNetworking": 5.0, "VoiceKit": 4.8, "HeroPage": 4.7,
    "StickerKit": 3.8, "ShareSheet": 3.4, "CacheKit": 3.2,
    "LaunchArguments": 3.0, "AppPreferences": 2.8, "CoreRealtime": 2.7,
    "LocalStore": 2.3, "CoreStorage": 2.2, "EntityStore": 1.8,
    "AuthInterface": 1.8, "CoreModels": 1.8, "TestSupport": 1.7,
}
DEFAULT_LANE_MINUTES = 5.0

# The repository's guards read every source and every manifest, so a change
# anywhere can break one: every run that builds anything runs them (#2371).
# They need no simulator, so they run on Ubuntu (ci.yml, `guards`), where a
# machine is always free, and never take a lane (#3152).
UBUNTU_LANES = ("Packages/Tools/RepoGuards",)

# FEW JOBS, EACH ONE LONG (#3172). GitHub hands out about ten Macs an hour while
# jobs wait, whether we hold none or three, and drops a job that has waited some
# twenty minutes: on the night measured, 79 of 201 never got a machine. What
# costs is how many times we ask, not how long a job lasts. So the packages are
# packed into jobs of about this many minutes, one after another in each: 8 jobs
# for the full suite, where 25 ran before.
PACK_MINUTES = 30.0

# Never two of these in one pack: they are the longest, and the likeliest to go
# red on a busy machine, which sends the whole pack back.
APART = {"Feed", "Maps", "MediaPlayback"}

# Lanes that run on GitHub's hosted Macs (Xcode 26) rather than the
# self-hosted Mac (Xcode 27), side by side with it (#2370). One Mac runs one
# job at a time, and a run's lanes queued there one after another for hours
# while the five hosted slots held two jobs.
#
# ⚠️ DATA AND LOGIC ONLY. A hosted runner is a slower, shared VM (Chat: 6.5 min
# there, 4.3 on the Mac), and the suites that measure time, play media or
# animate — Feed, Upload, Maps, CoreNavigation, MediaPlayback, HeroPage,
# EmoteKit, VoiceKit, Profile, DesignSystem's toasts — went red there on
# starvation (#599, #2392). They stay on the Mac. A package not listed runs on
# the Mac: a new package needs no entry to be tested, only to be moved.
HOSTED_LANES = {
    "CoreModels", "AuthInterface", "CoreStorage", "CoreRealtime", "LocalStore",
    "CacheKit", "EntityStore", "CoreNetworking", "LaunchArguments",
    "TestSupport",
    "Chat", "Search", "Auth", "Notifications", "StickerKit", "ShareSheet",
}

DEP_RE = re.compile(r'\.package\(\s*path:\s*"([^"]+)"')
NAME_RE = re.compile(r'name:\s*"([^"]+)"')


def packages():
    """dir -> {name, has_tests, deps (dirs)} for every local package."""
    found = {}
    for dirpath, dirnames, filenames in os.walk(os.path.join(ROOT, "Packages")):
        dirnames[:] = [d for d in dirnames if d != ".build"]
        if "Package.swift" not in filenames:
            continue
        manifest = os.path.join(dirpath, "Package.swift")
        text = open(manifest, encoding="utf-8").read()
        name = NAME_RE.search(text)
        if not name:
            continue
        rel = os.path.relpath(dirpath, ROOT)
        tests = os.path.join(dirpath, "Tests")
        has_tests = os.path.isdir(tests) and any(
            f.endswith(".swift")
            for _, _, fs in os.walk(tests)
            for f in fs
        )
        deps = {
            os.path.relpath(os.path.normpath(os.path.join(dirpath, p)), ROOT)
            for p in DEP_RE.findall(text)
        }
        found[rel] = {"name": name.group(1), "has_tests": has_tests, "deps": deps}
    return found


def changed_files(base_sha):
    out = subprocess.run(
        ["git", "diff", "--name-only", base_sha, "HEAD"],
        capture_output=True, text=True, cwd=ROOT,
    )
    if out.returncode != 0:
        return None  # cannot tell what changed -> caller selects everything
    return [f for f in out.stdout.splitlines() if f]


def select(pkgs, files):
    """Directly-touched packages, or None when the change selects everything."""
    touched = set()
    for f in files:
        if f.startswith(EVERYTHING):
            return None
        if f.startswith(APP_ONLY) or ("/" not in f and f.endswith(".md")):
            continue
        if f.startswith("Packages/"):
            owner = max(
                (d for d in pkgs if f.startswith(d + "/")),
                key=len,
                default=None,
            )
            if owner:
                touched.add(owner)
                continue
        return None  # unrecognised path: fail safe
    return touched


def closure(pkgs, touched):
    """Touched packages plus everything that transitively depends on them."""
    dependents = {d: set() for d in pkgs}
    for d, meta in pkgs.items():
        for dep in meta["deps"]:
            if dep in dependents:
                dependents[dep].add(d)
    affected, queue = set(touched), list(touched)
    while queue:
        for d in dependents.get(queue.pop(), ()):
            if d not in affected:
                affected.add(d)
                queue.append(d)
    return affected


def lanes(name, d):
    """What `run_lanes.sh` runs for a package: `dir name run`, `-` for a plain run.

    A package listed twice in a row tests twice on one build, in two processes.

    MediaPlayback's layer class is chosen once per process and defaults to
    AVSampleBufferDisplayLayer, so one run never covers the other backing: its
    second forwards AVSBDL_RENDER=0 for the legacy AVPlayerLayer.

    Feed's tests run in halves (test_shard.py). In one process, some 360 video
    layers were alive at once and took the display lock from the main thread:
    five of eight local runs hit three tests' 600 s limit, develop's sources
    included (2026-12-25).
    """
    runs = {"MediaPlayback": ("-", "0"), "Feed": ("1/2", "2/2")}.get(name, ("-",))
    return " ".join(f"{d} {name} {run}" for run in runs)


def pack(names):
    """`names` in as few jobs of about `PACK_MINUTES` as hold them, balanced.

    The longest first, each into the shortest job so far. One package longer
    than a pack has a job of its own.
    """
    def minutes(name):
        return LANE_MINUTES.get(name, DEFAULT_LANE_MINUTES)
    if not names:
        return []
    ordered = sorted(names, key=lambda n: (-minutes(n), n))
    count = max(1, math.ceil(sum(map(minutes, names)) / PACK_MINUTES), len(APART & set(names)))
    while True:
        jobs = [[] for _ in range(count)]

        def load(job):
            return sum(map(minutes, job))
        for name in ordered:
            free = [job for job in jobs if name not in APART or not APART & set(job)]
            min(free, key=load).append(name)
        # A job over the limit is one package alone, or one job more is needed.
        if all(len(job) <= 1 or load(job) <= PACK_MINUTES for job in jobs):
            return sorted((job for job in jobs if job), key=load, reverse=True)
        count += 1


def entries(pkgs, dirs, hosted_only=False, mac_only=False):
    """(self-hosted Mac jobs, hosted jobs), each longest first.

    `hosted_only` (MACOS_RUNNER=github, the Mac off): every lane is hosted.
    `mac_only` (HOSTED_LANES_ON_MAC=1, GitHub's macOS capacity out): every lane
    is the Mac's, `HOSTED_LANES` included. `hosted_only` wins when both are set.
    """
    where = {pkgs[d]["name"]: d for d in dirs if pkgs[d]["has_tests"]}
    # Split before packing, so a pack never mixes the two machines.
    hosted = {n for n in where if hosted_only or (not mac_only and n in HOSTED_LANES)}
    return tuple(
        [{"label": ", ".join(job), "lanes": " ".join(lanes(n, where[n]) for n in job)} for job in pack(names)]
        for names in (set(where) - hosted, hosted)
    )


def docs_only(files):
    """True when every changed file is documentation: nothing to build or test.

    Deliberately narrow — `.md` and nothing else, and never under a
    `Resources/` or `Fixtures/` directory: a README there can be bundled (or be
    named by a manifest), so it is a build input like any other resource. No
    DocC catalog exists to make Markdown elsewhere an input either.
    """
    def is_doc(f):
        parts = f.split("/")
        return f.endswith(".md") and "Resources" not in parts and "Fixtures" not in parts
    return bool(files) and all(is_doc(f) for f in files)


def choose(pkgs, files, dependents=False, merged=False):
    """(package dirs to test, whether to build the app, why).

    `files` is what the pull request changes, None when it is not one or the
    change cannot be read. `dependents` adds the packages that depend on the
    changed ones, at any depth. `merged`: a push to develop, which tests no
    package. The full suite does, once a day or when asked for (#3172).
    """
    if merged:
        return set(), True, "a merge - app build and guards; the full suite runs once a day"
    testable = {d for d, m in pkgs.items() if m["has_tests"] and d not in UBUNTU_LANES}
    if files is None:
        return testable, True, "the full suite, or no diff to read - testing everything"
    if docs_only(files):
        return set(), False, "documentation only - nothing to build or test"
    touched = select(pkgs, files)
    if touched is None:
        return testable, True, "change reaches outside the packages - testing everything"
    if not touched:
        return set(), True, "no package touched - app build and guards only"
    names = ", ".join(sorted(pkgs[d]["name"] for d in touched))
    if dependents:
        return closure(pkgs, touched) & testable, True, f"touched: {names}, and what depends on them"
    return touched & testable, True, f"touched: {names}"


def main():
    pkgs = packages()
    base = os.environ.get("BASE_SHA", "").strip()
    dependents = os.environ.get("TEST_DEPENDENTS", "").strip() == "true"
    merged = os.environ.get("EVENT", "").strip() == "push"
    chosen, build_app, why = choose(pkgs, changed_files(base) if base else None, dependents, merged)
    if os.environ.get("ALREADY_TESTED", "").strip() == "true":
        chosen, build_app, why = set(), False, "this commit has passed the full suite - nothing to test again"

    hosted_only = os.environ.get("MACOS_RUNNER", "").strip() == "github"
    # GitHub's hosted macOS capacity out (#2484's runs, 2026-11-17: lanes
    # cancelled with "not acquired by Runner of type hosted"): the hosted lanes
    # join the Mac's. `compile tests` covers every Mac lane, so they still
    # compile on Xcode 26 there.
    mac_only = not hosted_only and os.environ.get("HOSTED_LANES_ON_MAC", "").strip() == "1"
    matrix, hosted = entries(pkgs, chosen, hosted_only=hosted_only, mac_only=mac_only)
    print(f"Reason: {why}")
    print(f"App build: {'yes' if build_app else 'no'}")
    print(f"Jobs: {len(matrix)} on the self-hosted Mac, {len(hosted)} on GitHub's hosted Macs"
          + (" (MACOS_RUNNER=github: every lane hosted)" if hosted_only else "")
          + (" (HOSTED_LANES_ON_MAC=1: every lane on the Mac)" if mac_only else ""))
    for where, jobs in (("Mac", matrix), ("hosted", hosted)):
        for e in jobs:
            print(f"  - [{where}] {e['label']}")
    out = os.environ.get("GITHUB_OUTPUT")
    if out:
        with open(out, "a", encoding="utf-8") as fh:
            fh.write(f"matrix={json.dumps(matrix, separators=(',', ':'))}\n")
            fh.write(f"count={len(matrix)}\n")
            fh.write(f"hosted_matrix={json.dumps(hosted, separators=(',', ':'))}\n")
            fh.write(f"hosted_count={len(hosted)}\n")
            fh.write(f"app={'true' if build_app else 'false'}\n")
    else:
        print(json.dumps({"mac": matrix, "hosted": hosted}, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
