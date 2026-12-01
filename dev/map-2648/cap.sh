#!/bin/zsh
# cap.sh install | run <name> <secs> [args…] | shot <name> <delay> [secs] [args…] | shutdown
#   run:  launches the app with the faces and the shapes, logs to $OUT/<name>.log until a `MAPFACES … done` line.
#   shot: launches, waits <delay> s, takes a screenshot, keeps a 640 px jpg in dev/map-2648/<name>.jpg.
#   Media faces are rounded squares by default; CIRCLES=1 adds -map-face-circles (every face a circle).
S=/private/tmp/claude-501/-Users-arnaud-Documents-core-platform-ios--claude-worktrees-issues-blur-gradient-bottom-c02319/ee31791a-28b5-4f8d-95d6-3c60bb8d6c5b/scratchpad
OUT=$S/cap2648; SIM=9A06A419-9318-4306-95D8-1B4BABB2735F; BID=cn.wynn.core-platform-ios
APP=$S/dd-2645/Build/Products/Debug-iphonesimulator/core-platform-ios.app
DEV=$S/wt-2648/dev/map-2648
mkdir -p $OUT
launch() {
  local name=$1; shift
  timeout ${SECS:-60} xcrun simctl launch --console-pty --terminate-running-process $SIM $BID -mock-auto-login \
    -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers ${CIRCLES:+-map-face-circles} "$@" \
    > $OUT/$name.log 2>&1 &
  echo $!
}
case $1 in
install)
  xcrun simctl boot $SIM 2>/dev/null; xcrun simctl bootstatus $SIM -b >/dev/null 2>&1
  xcrun simctl ui $SIM appearance light
  xcrun simctl install $SIM $APP && echo installed ;;
run)
  name=$2; secs=$3; shift 3
  xcrun simctl terminate $SIM $BID >/dev/null 2>&1; sleep 1
  lp=$(SECS=$secs launch $name "$@")
  i=0; while [ $i -lt $secs ]; do sleep 2; i=$((i+2)); grep -qE 'MAPFACES (run|sweep|top3-run) done' $OUT/$name.log && break; kill -0 $lp 2>/dev/null || break; done
  sleep 1; kill $lp 2>/dev/null; wait $lp 2>/dev/null; true
  grep -E 'MAPFACES (run|sweep|top3-run) done' $OUT/$name.log | head -1 ;;
shot)
  name=$2; delay=$3; secs=${4:-$((delay + 4))}; shift 4
  xcrun simctl terminate $SIM $BID >/dev/null 2>&1; sleep 1
  lp=$(SECS=$secs launch $name "$@")
  sleep $delay
  xcrun simctl io $SIM screenshot --type=png $OUT/$name.png >/dev/null 2>&1
  sips -Z 640 -s format jpeg -s formatOptions 80 $OUT/$name.png --out $DEV/$name.jpg >/dev/null && ls -la $DEV/$name.jpg
  sleep 2; kill $lp 2>/dev/null; wait $lp 2>/dev/null; true ;;
shutdown)
  xcrun simctl shutdown $SIM ;;
esac
