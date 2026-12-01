#!/bin/zsh
# dr2626.sh install | run <name> <secs> [args…]: unattended device runs (#2626). Never uninstalls.
S=/private/tmp/claude-501/-Users-arnaud-Documents-core-platform-ios--claude-worktrees-issues-blur-gradient-bottom-c02319/ee31791a-28b5-4f8d-95d6-3c60bb8d6c5b/scratchpad
DEV=00008150-001C11C014EA401C; O=$S/dev2628; mkdir -p $O
APP=$S/dd-device/Build/Products/Debug-iphoneos/core-platform-ios.app
case $1 in
install)
  timeout 300 xcrun devicectl device install app --device $DEV "$APP" 2>&1 | tail -3 ;;
run)
  name=$2; T=$3; shift 3
  echo "== $name $(date +%H:%M:%S)"
  timeout $((T + 20)) xcrun devicectl device process launch --console --terminate-existing --device $DEV cn.wynn.core-platform-ios -- -mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers "$@" > $O/$name.log 2>&1 &
  pid=$!; i=0
  while [ $i -lt $T ]; do sleep 2; i=$((i+2)); grep -qE 'MAPFACES (run|sweep) done' $O/$name.log && break; kill -0 $pid 2>/dev/null || break; done
  sleep 2; kill $pid 2>/dev/null; wait $pid 2>/dev/null
  if grep -qE 'Locked|FBSOpenApplicationErrorDomain' $O/$name.log; then echo "LOCKED"; grep -E 'Locked|FBSOpen' $O/$name.log | head -2; exit 7; fi
  grep -E 'MAPFACES (run|sweep) done' $O/$name.log | head -1; grep -E 'CoreDeviceError|map-error|MAPFACES error' $O/$name.log | head -3 ;;
esac
