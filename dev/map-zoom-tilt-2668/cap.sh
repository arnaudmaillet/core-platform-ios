#!/bin/zsh
# cap2668b.sh install [udid] | run <name> [rec] -- <args...> | shot <udid> <name> <look> -- <args...> | shutdown [udid]
# Simulator runs for #2668 part 2 (the zoom tilt). Every run passes
# -mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers; pass -map-zoom-tilt-run and the flags.
S=${S:?set S to the scratchpad}
OUT=$S/cap2668b; SIM=9A06A419-9318-4306-95D8-1B4BABB2735F; BID=cn.wynn.core-platform-ios
APP=$S/dd-2668/Build/Products/Debug-iphonesimulator/core-platform-ios.app
DEV=$S/wt-2668b/dev/map-zoom-tilt-2668
BASE=(-mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers)
mkdir -p $OUT $DEV
cmd=$1; shift
case $cmd in
install)
  udid=${1:-$SIM}
  xcrun simctl boot $udid 2>/dev/null; xcrun simctl bootstatus $udid -b >/dev/null 2>&1
  xcrun simctl ui $udid appearance light
  xcrun simctl install $udid $APP && echo installed $udid ;;
run)
  # run <name> [rec] -- <args>: the tilt run, logged until "MAPTILT run done" (90 s at most), filmed with rec.
  name=$1; rec=$2; while [[ $1 != "--" && $# -gt 0 ]]; do shift; done; shift
  xcrun simctl terminate $SIM $BID >/dev/null 2>&1; sleep 1
  if [[ $rec == rec ]]; then
    timeout 100 xcrun simctl io $SIM recordVideo --codec h264 --force $OUT/$name.mp4 >/dev/null 2>&1 &
    rp=$!; sleep 1
  fi
  timeout 90 xcrun simctl launch --console-pty --terminate-running-process $SIM $BID $BASE "$@" > $OUT/$name.log 2>&1 &
  lp=$!
  for i in {1..90}; do grep -q "MAPTILT run done" $OUT/$name.log 2>/dev/null && break; sleep 1; done
  [[ -n $rp ]] && { kill -INT $rp 2>/dev/null; wait $rp 2>/dev/null; }
  kill $lp 2>/dev/null; wait $lp 2>/dev/null
  xcrun simctl terminate $SIM $BID >/dev/null 2>&1
  grep -E "MAPTILT|MAPFACES phase|edge-zoom\]|3D objects|base style" $OUT/$name.log ;;
shot)
  # shot <udid> <name> <look> -- <args>: a screenshot at Street during the run's rest, kept at 640 px.
  udid=$1; name=$2; look=$3; shift 3; [[ $1 == "--" ]] && shift
  xcrun simctl ui $udid appearance $look
  xcrun simctl terminate $udid $BID >/dev/null 2>&1; sleep 1
  timeout 90 xcrun simctl launch --console-pty --terminate-running-process $udid $BID $BASE "$@" > $OUT/$name.log 2>&1 &
  lp=$!
  for i in {1..80}; do grep -q "MAPTILT step=street-pan" $OUT/$name.log 2>/dev/null && break; sleep 1; done
  sleep 1.5
  xcrun simctl io $udid screenshot --type=png $OUT/$name.png >/dev/null 2>&1
  sips -Z 640 -s format jpeg -s formatOptions 80 $OUT/$name.png --out $DEV/$name.jpg >/dev/null && echo "shot $DEV/$name.jpg"
  kill $lp 2>/dev/null; wait $lp 2>/dev/null
  xcrun simctl terminate $udid $BID >/dev/null 2>&1
  grep -E "MAPTILT step=street" $OUT/$name.log ;;
shutdown)
  udid=${1:-$SIM}
  xcrun simctl ui $udid appearance light; xcrun simctl shutdown $udid ;;
esac
