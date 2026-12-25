#!/bin/bash
# Runs a test job's lanes, one after another (ci.yml, `test` and `test-hosted`).
#
# LANES is `dir name run` per package; run is `-`, `0` (the legacy
# AVPlayerLayer) or `1/2` (that share of the tests, test_shard.py)
# (select_packages.py): a job holds several, paying its fixed cost (a machine,
# checkout, Xcode, mirrors, a simulator boot) once. One that fails does not stop
# the next, and the job's summary names them. Each package gets its own
# DerivedData, in the job's temporary directory, so no module leaks onto
# another's search path; it is deleted once the package's tests have run.
# One listed twice in a row (MediaPlayback, Feed) tests twice on its one build.
#
# Reads LANES, NO_INDEX, GITHUB_WORKSPACE, RUNNER_TEMP and GITHUB_STEP_SUMMARY.
# `bash -e`, as the `run:` step this was, and pipefail.
set -eo pipefail
SPM="$GITHUB_WORKSPACE/.spm"
read -ra FIELDS <<< "$LANES"

# ⚠️ THE MAC'S LANES COMPILE THROUGH A CACHE THAT OUTLIVES THE RUN (#2370).
# A Mac lane was mostly its build: Profile 8 min of compiling for 48 s of
# tests, 38 of the Mac's 65 backstop minutes (run 43607137004). Every
# package builds alone in its own DerivedData, deleted afterwards, so the
# shared graph (SwiftProtobuf, Connect, CoreModels, DesignSystem…) compiled
# again in every lane of every run. Compilation caching keys each compile on
# its inputs and its whole command line, search paths included, so unlike a
# shared DerivedData it hides no missing dependency (#127). The keys hold
# absolute paths, which are the same on the Mac from run to run (the
# workspace, `.spm`, `$RUNNER_TEMP/DerivedData/<package>`), so the store the
# last run left answers this run's unchanged modules. Measured on the Mac
# (Xcode 27.2, Profile, `build-for-testing` twice from an empty DerivedData
# at the same path): 2,319 s cold, 491 s warm, 465 hits and no miss, a
# 971 MB store.
#
# The Mac runs one job at a time, so the store has one writer.
#
# ⚠️ THE MAC'S DISK IS ITS OWNER'S, AND A FULL ONE TOOK THE RUNNER DOWN
# (2026-11-13). Before every package, not once per job: the store is
# emptied past CAS_LIMIT_GB, or whenever the disk has less than
# CAS_FLOOR_GB free — room for a package's ~3 GB DerivedData and the
# owner's own work. It refills from the next lanes. Hosted runners keep
# their cold builds: their disk is fresh every job.
CACHE=()
if [ "${RUNNER_ENVIRONMENT:-}" = "self-hosted" ]; then
  CAS="$HOME/Library/Caches/core-platform-ios-ci-cas"
  CAS_LIMIT_GB="${CAS_LIMIT_GB:-15}"
  CAS_FLOOR_GB="${CAS_FLOOR_GB:-25}"
  CACHE=(COMPILATION_CACHE_ENABLE_CACHING=YES "COMPILATION_CACHE_CAS_PATH=$CAS"
         COMPILATION_CACHE_ENABLE_DIAGNOSTIC_REMARKS=YES)
fi
trim_cache() {
  [ ${#CACHE[@]} -ne 0 ] && [ -d "$CAS" ] || return 0
  local used free
  used=$(du -sk "$CAS" | cut -f1)
  free=$(df -k "$HOME" | awk 'NR == 2 {print $4}')
  if [ "$used" -gt $((CAS_LIMIT_GB * 1024 * 1024)) ] || [ "$free" -lt $((CAS_FLOOR_GB * 1024 * 1024)) ]; then
    echo "Compilation cache emptied: $((used / 1024 / 1024)) GB used, $((free / 1024 / 1024)) GB free on the disk"
    rm -rf "${CAS:?}"
  fi
}
FAILED=()
for ((i = 0; i < ${#FIELDS[@]}; i += 3)); do
  DIR="${FIELDS[i]}"; NAME="${FIELDS[i+1]}"; RUN="${FIELDS[i+2]}"
  LABEL="$NAME"
  AVSBDL=""; FILTER=()
  case "$RUN" in
    -) ;;
    */*)
      LABEL="$NAME ($RUN)"
      # No filter would run every test and read as green: stop instead.
      SHARD=$(python3 "$GITHUB_WORKSPACE/.github/scripts/test_shard.py" \
        "$GITHUB_WORKSPACE/$DIR" "${RUN%/*}" "${RUN#*/}")
      [ -n "$SHARD" ] || { echo "::error::$LABEL: no test filter"; exit 1; }
      read -ra FILTER <<< "$SHARD" ;;
    *) AVSBDL="$RUN"; LABEL="$NAME (legacy AVPlayerLayer)" ;;
  esac
  echo "::group::$LABEL"
  trim_cache
  DERIVED="$RUNNER_TEMP/DerivedData/$NAME"
  LOG="$RUNNER_TEMP/lane-$NAME.log"
  if ! (
    # xcodebuild hands TEST_RUNNER_* on to the tests, without the prefix.
    [ -z "$AVSBDL" ] || export TEST_RUNNER_AVSBDL_RENDER="$AVSBDL"
    cd "$GITHUB_WORKSPACE/$DIR"

    # On a fresh runner xcodebuild reports "Supported platforms for
    # the buildables is empty" and falls back to My Mac unless the
    # package resolves first.
    xcodebuild -resolvePackageDependencies -scheme "$NAME" -clonedSourcePackagesDirPath "$SPM"

    # Multi-product packages (e.g. CoreNetworking + CoreNetworkingMocks)
    # put the test action on the auto-generated "<name>-Package"
    # scheme, not the product scheme; single-product packages only
    # have "<name>". Prefer -Package when it exists.
    SCHEME="$NAME"
    if xcodebuild -list -clonedSourcePackagesDirPath "$SPM" 2>/dev/null \
         | grep -qE "^[[:space:]]+${NAME}-Package$"; then
      SCHEME="${NAME}-Package"
    fi
    echo "Using scheme: $SCHEME"

    # CoreSimulator enumerates its devices lazily, and asking too
    # early gets an answer with the "Any iOS Simulator Device"
    # placeholder and nothing else (run 33816841427: MediaPlayback
    # green and red on the same scheme). Warm the list, then retry.
    xcrun simctl list devices available >/dev/null 2>&1 || true

    # A concrete iPhone simulator from xcodebuild's own destination
    # list for THIS scheme (guaranteed valid). The `|| true` on the
    # assignments: under `bash -e` and pipefail a grep that matches
    # nothing would abort here, before the diagnostic below runs.
    DEST_ID=""
    for attempt in 1 2 3 4 5 6; do
      DESTS=$(xcodebuild -scheme "$SCHEME" -showdestinations \
        -clonedSourcePackagesDirPath "$SPM" 2>&1) || true
      DEST_ID=$(printf '%s\n' "$DESTS" \
        | grep 'platform:iOS Simulator' | grep -iE 'name:iPhone' \
        | grep -oE 'id:[0-9A-Fa-f-]+' | head -1 | cut -d: -f2) || true
      if [ -n "$DEST_ID" ]; then
        break
      fi
      echo "attempt $attempt: no iPhone destination yet, retrying"
      printf '%s\n' "$DESTS" | tail -20
      sleep 10
    done
    if [ -z "$DEST_ID" ]; then
      echo "::error::No iPhone simulator destination for scheme $SCHEME after 6 attempts"
      xcrun simctl list runtimes | grep -i ios >&2 || true
      exit 1
    fi
    echo "Using simulator id=$DEST_ID (attempt $attempt)"

    # ⚠️ DO NOT BOOT THE SIMULATOR DURING THE BUILD (PR #354: a
    # first boot on a 3-core, 7 GB runner starves the compiler). The
    # boot stays where `xcodebuild test` puts it, after the build;
    # a job's later packages find it booted.
    #
    # No sysdiagnose on a red test: it added ~1m40s to every failing
    # lane (run 36904429986) and nothing ever downloads it.
    lane() {
      xcodebuild test -scheme "$SCHEME" -destination "id=$DEST_ID" \
        -clonedSourcePackagesDirPath "$SPM" -derivedDataPath "$DERIVED" \
        -skipMacroValidation "$NO_INDEX" \
        -collect-test-diagnostics never ${FILTER[@]+"${FILTER[@]}"} "$@" 2>&1 | tee "$LOG"
    }
    if ! lane "${CACHE[@]}"; then
      # A crash of the build service is the cache's fault, not the
      # change's (as `build app` does): build again without it.
      [ ${#CACHE[@]} -ne 0 ] && grep -q "build system has crashed" "$LOG" || exit 1
      echo "::warning::$NAME: the build service crashed with compilation caching on; building without it"
      rm -rf "$DERIVED"
      # ⚠️ EXPLICIT: `set -e` does not apply inside an `if` condition, so a
      # failed retry would otherwise leave the subshell on the echo below and
      # read as green.
      lane || exit 1
    fi
    if [ ${#CACHE[@]} -ne 0 ]; then
      echo "Compilation cache ($NAME): $(grep -c '^Cache hit' "$LOG" || true) hits, $(grep -c '^Cache miss' "$LOG" || true) misses"
    fi
    exit 0
  ); then
    FAILED+=("$LABEL")
    echo "::error::$LABEL failed"
  fi
  # The same package next: its second run needs the build it just made.
  [ "${FIELDS[i+3]:-}" = "$DIR" ] || rm -rf "$DERIVED"
  rm -f "$LOG"
  echo "::endgroup::"
done
if [ ${#FAILED[@]} -ne 0 ]; then
  printf -v NAMES '%s, ' "${FAILED[@]}"
  echo "::error::Failed in this job: ${NAMES%, }"
  echo "**Failed:** ${NAMES%, }" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
  exit 1
fi
