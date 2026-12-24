#!/usr/bin/env python3
"""Choose which package test lanes a run needs.

A PULL REQUEST TESTS THE PACKAGES IT CHANGES, AND NOTHING ELSE (#3152). It used
to test every package that depends on them too, at any depth: 19 Mac jobs for
the median pull request, 217 minutes of machine, and about three hours to go
green on the five macOS runners GitHub gives. Replayed on 83 runs, the changed
packages alone take 4 jobs and 51 minutes.

What this gives up, on the owner's decision: a change that breaks a package
depending on it is found by develop's run, after the merge. Three things bound
it. `build app` compiles every package in every pull request, so only a test
can break unseen. Pushes to develop always run the full set. And anything the
mapping does not recognise selects everything, so a new top-level directory
fails safe rather than silently testing nothing.

A pull request that wants the packages depending on its own (a change to a
shared contract, say) asks for them with the label `ci: test dependents`, set
before the push: the closure is computed from the manifests, where
`Package.swift` declares its local dependencies as
`.package(path: "../../Kit/CoreModels")`.
"""

import json
import os
import re
import subprocess
import sys

ROOT = subprocess.run(
    ["git", "rev-parse", "--show-toplevel"],
    capture_output=True, text=True, check=True,
).stdout.strip()

# Paths that cannot affect a package test, because no package depends on them.
APP_ONLY = ("App/", "UITests/", "core-platform-ios.xcodeproj/", "dev/")
# Paths that select everything: the CI definition itself, and the tooling that
# generates sources into the packages.
EVERYTHING = (".github/", "Scripts/", "buf.gen.yaml")

# Median minutes per lane on the hosted runner: the last 15 green develop
# runs, 2026-11-11 to 11-12, measured for #2370. Only the ORDER matters:
# lanes are started in matrix order under `max-parallel`, so the longest go
# first and the short ones fill the gaps at the end. Alphabetical order once
# started Upload LAST and ran it alone for its whole length; the October
# table had CoreNavigation at 3 min (12.3 now), so it started last and ended
# four wide runs in five. A package missing here sorts as an average one; the
# table needs no upkeep to stay correct, only to stay optimal. Refresh it from
# `gh run list --workflow CI --branch develop` when lanes drift.
LANE_MINUTES = {
    "Feed": 15.9, "Upload": 14.7, "Maps": 12.7, "CoreNavigation": 12.3,
    "Chat": 10.2, "Profile": 10.2, "MediaPlayback": 9.6,
    "MediaPlayback (legacy AVPlayerLayer)": 8.8, "Search": 8.3,
    "DesignSystem": 8.1, "EmoteKit": 7.6, "PostGrid": 7.1, "HeroPage": 6.8,
    "CoreNetworking": 6.2, "Notifications": 6.1, "VoiceKit": 5.6,
    "StickerKit": 5.6, "Auth": 5.3, "MediaCore": 5.3, "ShareSheet": 4.8,
    "CacheKit": 4.7, "LocalStore": 3.4, "CoreRealtime": 3.3,
    "CoreStorage": 3.2, "AuthInterface": 3.2, "EntityStore": 2.9,
    "CoreModels": 2.6,
}
DEFAULT_LANE_MINUTES = 5.0

# The repository's guards read every source and every manifest, so a change
# anywhere can break one: every run that builds anything runs them (#2371).
# They need no simulator, so they run on Ubuntu (ci.yml, `guards`), where a
# machine is always free, and never take a lane (#3152).
UBUNTU_LANES = ("Packages/Tools/RepoGuards",)

# Lanes split across jobs (#2370): Feed runs ~2,600 tests, about 10 of its 17
# minutes in execution, and ends most wide runs. `test_shard.py` balances its
# suites; the last shard skips what the others took, so no test is lost.
SHARDS = {"Packages/Features/Feed": 2}

# Lanes this short share a job (#2370): every job pays ~2.6 min of fixed cost
# (checkout, Xcode, mirrors, package graph, a simulator boot), more than a
# small lane's own build and tests. They run one after another in one job,
# in batches of about this many minutes.
SMALL_LANE_MINUTES = 5.6
BATCH_MINUTES = 12.0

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


def lane(meta, d, **extra):
    """One matrix entry. `lanes` is what the job runs, one after another:
    `dir name scheme shard` each, `-` for an empty field."""
    entry = {"label": meta["name"], "name": meta["name"], "dir": d,
             "scheme": "", "avsbdl": "", "shard": ""}
    entry.update(extra)
    return entry


def with_lanes(entry):
    def field(value):
        return value or "-"
    entry["lanes"] = " ".join(
        f"{e['dir']} {e['name']} {field(e['scheme'])} {field(e['shard'])}"
        for e in entry.pop("_batch", [entry])
    )
    return entry


def batched(small):
    """Small lanes packed into jobs of about `BATCH_MINUTES` each.

    First fit, longest first: each lane joins the first job it still fits in,
    so a one-minute lane rides along with others instead of paying a job's
    fixed cost alone.
    """
    jobs, loads = [], []
    for e in sorted(small, key=lambda e: -LANE_MINUTES.get(e["label"], DEFAULT_LANE_MINUTES)):
        cost = LANE_MINUTES.get(e["label"], DEFAULT_LANE_MINUTES)
        for index, load in enumerate(loads):
            if load + cost <= BATCH_MINUTES:
                jobs[index].append(e)
                loads[index] += cost
                break
        else:
            jobs.append([e])
            loads.append(cost)
    out = []
    for group in jobs:
        if len(group) == 1:
            out.append(group[0])
            continue
        label = "small: " + ", ".join(e["label"] for e in group)
        out.append({"label": label, "name": group[0]["name"], "dir": group[0]["dir"],
                    "scheme": "", "avsbdl": "", "shard": "", "_batch": group,
                    "_minutes": sum(LANE_MINUTES.get(e["label"], DEFAULT_LANE_MINUTES) for e in group)})
    return out


def entries(pkgs, dirs, hosted_only=False, mac_only=False):
    """(self-hosted Mac jobs, hosted jobs), each longest first.

    `hosted_only` (MACOS_RUNNER=github, the Mac off): every lane is hosted.
    `mac_only` (HOSTED_LANES_ON_MAC=1, GitHub's macOS capacity out): every lane
    is the Mac's, `HOSTED_LANES` included. `hosted_only` wins when both are set.
    """
    out = []
    for d in sorted(dirs):
        meta = pkgs[d]
        if not meta["has_tests"]:
            continue
        count = SHARDS.get(d, 1)
        if count > 1:
            for index in range(1, count + 1):
                out.append(lane(meta, d, label=f"{meta['name']} ({index}/{count})",
                                shard=f"{index}/{count}",
                                _minutes=LANE_MINUTES.get(meta["name"], DEFAULT_LANE_MINUTES) / count + 2.6))
            continue
        out.append(lane(meta, d))
    # MediaPlayback's AVSampleBufferDisplayLayer backing is the process default
    # and layerClass resolves once per process, so the lane above only ever
    # covers the new path. This second lane forwards AVSBDL_RENDER=0 for the
    # legacy AVPlayerLayer backing. It pins `MediaPlayback-Package`: since
    # the package has a second library (`MediaPlaybackFixtures`, #2516), the
    # `MediaPlayback` product scheme no longer carries the test target, and
    # only the -Package scheme does.
    mp = "Packages/Core/MediaPlayback"
    if mp in dirs and pkgs[mp]["has_tests"]:
        out.append({"label": "MediaPlayback (legacy AVPlayerLayer)",
                    "name": "MediaPlayback", "dir": mp,
                    "scheme": "MediaPlayback-Package", "avsbdl": "0", "shard": ""})
    def jobs(lanes):
        # The legacy-backing lane keeps a job of its own (its environment differs).
        small = [e for e in lanes if not e.get("shard") and not e["avsbdl"]
                 and LANE_MINUTES.get(e["label"], DEFAULT_LANE_MINUTES) <= SMALL_LANE_MINUTES]
        lanes = [e for e in lanes if e not in small] + batched(small)

        def minutes(e):
            return e.get("_minutes", LANE_MINUTES.get(e["label"], DEFAULT_LANE_MINUTES))
        # Longest first (stable, so ties keep their directory order).
        lanes.sort(key=lambda e: -minutes(e))
        for e in lanes:
            e.pop("_minutes", None)
        return [with_lanes(e) for e in lanes]

    # Split before batching, so a batch never mixes the two machines.
    hosted = [e for e in out if hosted_only or (not mac_only and e["name"] in HOSTED_LANES)]
    return jobs([e for e in out if e not in hosted]), jobs(hosted)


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


def choose(pkgs, files, dependents=False):
    """(package dirs to test, whether to build the app, why).

    `files` is what the pull request changes, None when it is not one or the
    change cannot be read. `dependents` adds the packages that depend on the
    changed ones, at any depth.
    """
    testable = {d for d, m in pkgs.items() if m["has_tests"] and d not in UBUNTU_LANES}
    if files is None:
        return testable, True, "not a pull request, or no diff - testing everything"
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
    chosen, build_app, why = choose(pkgs, changed_files(base) if base else None, dependents)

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
