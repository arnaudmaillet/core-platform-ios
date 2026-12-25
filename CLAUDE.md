@AGENTS.md

# Before you code

**Every change follows [`dev/engineering/BEFORE_YOU_CODE.md`](dev/engineering/BEFORE_YOU_CODE.md) before its first line of code** (owner, 2026-11-21, #2519). Read it from `origin/develop`:
- read the whole issue and its comments;
- find what exists;
- **survey the similar and neighbouring code at every layer and factor what it shares** (the same concept under the same rules gets one implementation; a coincidental resemblance stays apart);
- size the change.

A core or large change (a core service, a new package, a cross-feature contract, more than two pull requests) starts with the `/design-first` skill: research, a design doc, and the owner's approval before any code.

The rules are indexed in [`dev/engineering/README.md`](dev/engineering/README.md). Rules for the layer you edit load from `.claude/rules/`. Pull requests carry the checklist in `.github/pull_request_template.md`.

# Working in this repository (agent sessions)

Several Claude sessions work on this repository at once. These rules keep them
from fighting over `develop` and over CI.

## Finish before starting (#3153, the owner, 2026-12-24)

Checking and merging is what takes time here, not writing code.

- **One issue per problem, one pull request per batch.** A batch is 3 to 6
  issues of the **same area** (reader, map, publishing, messages…), one commit
  per issue, the change most likely to be refused last. Don't mix areas to fill
  it. An urgent fix (P0, a crash, a red `develop`) goes alone, and so does a
  risky piece of a large change.
- **A batch is built, tested and filmed once, as a whole**, not once per issue.
- **Three batches in progress at most, one agent per area.** In progress runs
  from the first line of code to the merge, waiting for CI or for the owner
  included. If all three wait for the owner, say so instead of starting a fourth.
- **No more than one pull request stacked on another.** If a third is needed,
  the first merges before it, or the work joins the same batch.
- **One iPhone build a day**, holding everything that waits for a check, with a
  short list: per issue, what to do and what should be seen.
  - What the owner approves merges the same day, once CI is green. What they
    refuse leaves the batch.
  - **Only tests, documentation and CI merge without waiting for the owner**,
    once CI is green. Refactoring waits for their approval, even when nothing
    changes on screen, and so do these rules (`CLAUDE.md`, `.claude/`). In
    doubt, it waits.
- **Look at a whole screen before coding its details.** Visual remarks on one
  screen are gathered and answered with one mockup of the whole block; coding
  starts once it is approved.
- **Take only issues labelled `now`.** `next` and `later` wait. The owner decides
  the order.

## Merging into `develop`

- One **coordinator session** merges, one pull request at a time, in queue
  order. Every other session opens its pull request and stops there: no
  `gh pr merge`, no auto-merge, no `update-branch`.
- `develop` does **not** require a pull request to be up to date before it
  merges. The coordinator merges a pull request as soon as **its own CI run**
  on its current head is green and it has no conflict: there is no second
  run. **The run you get when you open or push is the one that decides.**
- So open (or push to) a pull request only when the work is finished:
  - **rebase on a fresh `origin/develop` first**, so the run tests something
    close to what will land;
  - locally, **build the app in Debug, and run no test suite** (owner,
    2026-11-18). The Debug build, `#if DEBUG` code included, keeps a CI run
    from being spent on a compile error. The rest is CI's job: `build app`
    builds Debug and Release, and the lanes run the suites of the packages the
    change touches. Running those locally as well did the work twice and made every
    change wait for a free Mac. A test-only change needs no app build: build
    its package's tests (`build-for-testing`) and push.
  - CI compiles with Xcode 26, which can reject Swift that a local Xcode 27
    accepts.
  - While test lanes run on the self-hosted Mac (`MACOS_RUNNER` unset),
    **nothing is built, tested or filmed on it**: see "The owner's Mac does one
    thing at a time" in CI shape. The background QoS (`taskpolicy -b
    xcodebuild …`) limits CPU and disk, not memory: a Debug app build beside a
    Mac job turned #2449's Upload lane red (a video poster that failed to
    decode, 2026-11-14).
- Prefer independent pull requests based on `develop`. **Stack only for a real
  dependency.** A stacked pull request has to be replayed and tested again once
  its predecessor lands. When two sessions touch the same files, coordinate:
  one waits for the other to merge, or they stack.
- After opening a pull request, message the coordinator with its number, what
  it touches, and whether it is stacked.
- **Stacked pull requests**: base each one on the previous branch and tell the
  coordinator each pull request's *own* commit(s). The coordinator retargets it
  to `develop` and replays only those commits once its predecessor has landed.
- A conflict, or a red CI on your pull request, comes back to you. The
  coordinator never resolves it for you.
- Never delete a branch that another open pull request uses as its base:
  GitHub closes that pull request, and it cannot be reopened.

## Pushing to an open pull request

- **Commit locally; push only when the pull request's current CI run has
  finished, or when the work is ready for review.** Each push restarts that pull
  request's CI. Its lanes share a few macOS runners, four GitHub slots or
  one self-hosted Mac (see CI shape). A stale push makes every other
  session's lanes wait behind it.
- Batch a round of iterations into a single push.
- Stacked pull requests (base other than `develop`) run no CI, so pushing
  those is cheap.

## CI shape (`.github/workflows/ci.yml`)

- **A pull request tests only the packages it changes** (#3152, the owner,
  2026-12-24), plus `build app`, `guards`, `pipeline scripts` and `swiftlint`.
  `.github/scripts/select_packages.py` reads them from its diff. A path it does
  not know, a change to `.github/`, or one to `Scripts/generate-contracts.sh`
  selects every package. Any other script selects none.
  - So a pull request can be green and still break a test in a package that
    depends on the one it changed: the full suite finds it, the next day.
    When a change to a shared contract makes that likely, put the label
    `ci: test dependents` on the pull request **before pushing**: its run then
    also tests every package that depends on the changed ones.
- `guards` runs `Packages/Tools/RepoGuards` (the source scans and the package
  layering, #2371) on every pull request, on Ubuntu: it needs no Mac.
- **The packages are packed into jobs of about 30 minutes** (#3172), several
  packages one after another: GitHub has few Macs to give, so we ask for few.
  Eight jobs for the full suite. A job's summary names the packages that failed.
- **A merge on `develop` runs `build app`, the guards and the lint only.**
- **The full suite runs once a day** (12:17 UTC, when we start the fewest runs), and by
  hand on any branch: `gh workflow run ci.yml --ref <branch>`. It skips a commit
  it has already passed. It is the only check on two pull requests that are
  green apart but break together. **A red full suite blocks the queue**: its
  summary names what was merged since the last green one, and the session whose
  change broke it pushes a fix first, ahead of everything else.
- **A run that is red only because GitHub never gave its jobs a machine
  relaunches itself** (`relaunch.yml`, #3152): for the latest commit only, at
  most four times, and never when a job really failed. A merge's run waits
  until no other run is going; the full suite doesn't wait. Don't relaunch them
  by hand as well.
- Where each job runs:
  - `build app` (Debug + Release) always runs on GitHub's `macos-latest`,
    **Xcode 26**: the guard against Swift only Xcode 27 accepts.
    `compile tests (Xcode 26)` does the same for the Mac lanes' tests, so it
    runs only while lanes run on the Mac: `MACOS_RUNNER=github` skips it.
    `build app` builds Release twice (#2391): `core-platform-ios-production`, the real
    backend only, checked for mock symbols; and Demo, the mock target in Release.
  - `swiftlint` runs on `ubuntu-latest`, in SwiftLint's container (#2519,
    #2543). A pull request lints the Swift files it changes, and **an error on
    a line it adds or modifies fails `build-test`**. Warnings, and errors on
    lines it doesn't touch, stay annotations. A push to develop lints every
    file and never fails: the count per rule goes to the job summary, and the
    report to the `swiftlint-report` artifact.
  - **The test lanes, by repository variable:**
    - `MACOS_RUNNER=github` (set again on 2026-11-24 by the owner: from
      2026-11-18 to 2026-11-24 `HOSTED_LANES_ON_MAC=1` sent every lane to the
      Mac, and local builds waited hours for it): **every lane runs on
      GitHub's `macos-latest`, Xcode 26**, four at a time for a pull request
      and three for the full suite. `compile tests (Xcode 26)` is skipped, since the
      lanes are Xcode 26 themselves. The self-hosted Mac stays free for local
      builds.
    - Unset: the data-and-logic lanes (`HOSTED_LANES` in
      `select_packages.py`) run on `macos-latest`. Every other lane runs on
      the **self-hosted Mac, Xcode 27**, one job at a time: the suites that
      measure time, play media or animate. `HOSTED_LANES_ON_MAC=1` sends the
      hosted lanes to the Mac too, for when GitHub has no macOS capacity
      (#2486).
    - On the Mac, every package builds from scratch: DerivedData lives in the
      job's temporary directory and is deleted after the package's tests, so
      no lane is green on a stale module. If the Mac is off, its lanes wait
      in the queue and the required `build-test` check never arrives.
  - **The owner's Mac does one thing at a time: a session's work or CI, never
    both** (the owner, 2026-12-25). CI goes there only as a fallback, with the
    owner's OK, while no session needs the Mac, usually for a night:
    1. Every session on the Mac stops its builds, its tests and its simulator,
       starts none, and tells the coordinator the Mac is free.
    2. Only then does the coordinator switch the variable.
    3. Afterwards the coordinator sets `MACOS_RUNNER=github` again. Sessions
       wait for its word that the runner has no job left, running or queued.
    Nothing makes the runner wait for a session, so step 1 is never skipped.
  - A rerun keeps the original run's variables. To pick up a changed
    variable, push a new commit (an empty one will do).
