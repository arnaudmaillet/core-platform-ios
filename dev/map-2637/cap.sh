#!/bin/zsh
# cap.sh install | run <name> <secs> [args…] (REC=1 also films; TOP= runs without -map-top-three) | mp4 <name> | strip <name> [fps] [cols] [start] [dur]
#        | slow <name> <start> <dur> (a 0.1× clip, 640 px) | grid <name> <out> <start> <dur> <fps> <cols> [crop] | shutdown
S=/private/tmp/claude-501/-Users-arnaud-Documents-core-platform-ios--claude-worktrees-issues-blur-gradient-bottom-c02319/ee31791a-28b5-4f8d-95d6-3c60bb8d6c5b/scratchpad
OUT=$S/cap2637; SIM=9A06A419-9318-4306-95D8-1B4BABB2735F; BID=cn.wynn.core-platform-ios
APP=$S/dd-2637/Build/Products/Debug-iphonesimulator/core-platform-ios.app
mkdir -p $OUT
case $1 in
install)
  xcrun simctl boot $SIM 2>/dev/null; xcrun simctl bootstatus $SIM -b >/dev/null 2>&1
  xcrun simctl ui $SIM appearance light
  xcrun simctl install $SIM $APP && echo installed ;;
run)
  name=$2; secs=$3; shift 3
  xcrun simctl terminate $SIM $BID >/dev/null 2>&1; sleep 1
  if [[ -n ${REC:-} ]]; then
    rm -f $OUT/$name.mov
    (timeout -s INT $((secs + 5)) xcrun simctl io $SIM recordVideo --codec=h264 --force $OUT/$name.mov > $OUT/$name.rec.log 2>&1 &)
    sleep 2
  fi
  timeout $secs xcrun simctl launch --console-pty --terminate-running-process $SIM $BID -mock-auto-login -select-tab 0 -idle-calm-off -map-engine-mapbox -map-packed-markers ${=TOP-"-map-top-three"} "$@" > $OUT/$name.log 2>&1 &
  lp=$!
  i=0; while [ $i -lt $secs ]; do sleep 2; i=$((i+2)); grep -qE 'MAPFACES (run|sweep|featured-run|top3-run) done' $OUT/$name.log && break; kill -0 $lp 2>/dev/null || break; done
  sleep 1; kill $lp 2>/dev/null; wait $lp 2>/dev/null
  if [[ -n ${REC:-} ]]; then pkill -INT -f "recordVideo --codec=h264 --force $OUT/$name.mov"; sleep 4; fi
  grep -E 'MAPFACES (run|sweep|featured-run|top3-run) done' $OUT/$name.log | head -1 ;;
mp4)
  ffmpeg -y -threads 2 -loglevel error -i $OUT/$2.mov -vf "fps=60,scale=-2:640" -c:v libx264 -pix_fmt yuv420p -movflags +faststart $OUT/$2.mp4 && ls -la $OUT/$2.mp4 ;;
strip)
  ffmpeg -y -threads 2 -loglevel error ${5:+-ss $5} ${6:+-t $6} -i $OUT/$2.mp4 -vf "fps=${3:-2},scale=200:-2,tile=${4:-12}x1:padding=4:color=white" -frames:v 1 $OUT/$2-strip.jpg && ls -la $OUT/$2-strip.jpg ;;
slow)
  ffmpeg -y -threads 2 -loglevel error -ss $3 -t $4 -i $OUT/$2.mp4 -vf "setpts=10*PTS,fps=60" -an -c:v libx264 -pix_fmt yuv420p -movflags +faststart $OUT/$2-slow-$3.mp4 && ls -la $OUT/$2-slow-$3.mp4 ;;
grid)
  n=$(python3 -c "import math;print(math.ceil($5*$6))"); rows=$(( (n + $7 - 1) / $7 ))
  ffmpeg -y -threads 2 -loglevel error -ss $4 -t $5 -i $OUT/$2.mp4 -vf "${8:+crop=$8,}scale=150:-2,fps=$6,tile=${7}x${rows}:padding=3:color=white" -frames:v 1 -q:v 5 $3 && ls -la $3 ;;
shutdown)
  xcrun simctl shutdown $SIM ;;
esac
