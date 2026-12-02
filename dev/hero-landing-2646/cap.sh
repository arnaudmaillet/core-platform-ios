#!/bin/zsh
# cap.sh install | run <name> <secs> [args…] (REC=1 also films) | mp4 <name> | slow <name> <start> <dur> <factor> | grid <name> <out> <start> <dur> <fps> <cols> [crop] | shutdown
S=/private/tmp/claude-501/-Users-arnaud-Documents-core-platform-ios--claude-worktrees-issues-blur-gradient-bottom-c02319/ee31791a-28b5-4f8d-95d6-3c60bb8d6c5b/scratchpad
OUT=$S/cap2646; SIM=9A06A419-9318-4306-95D8-1B4BABB2735F; BID=cn.wynn.core-platform-ios
APP=$S/dd-2646/Build/Products/Debug-iphonesimulator/core-platform-ios.app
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
  timeout $secs xcrun simctl launch --console-pty --terminate-running-process $SIM $BID -mock-auto-login -idle-calm-off -grab-geometry "$@" > $OUT/$name.log 2>&1
  if [[ -n ${REC:-} ]]; then pkill -INT -f "recordVideo --codec=h264 --force $OUT/$name.mov"; sleep 4; fi
  grep -c "\[sample\]" $OUT/$name.log ;;
mp4)
  ffmpeg -y -threads 2 -loglevel error -i $OUT/$2.mov -vf "fps=60,scale=-2:640" -c:v libx264 -pix_fmt yuv420p -movflags +faststart $OUT/$2.mp4 && ls -la $OUT/$2.mp4 ;;
slow)
  ffmpeg -y -threads 2 -loglevel error -ss $3 -t $4 -i $OUT/$2.mp4 -vf "setpts=${5:-4}*PTS,fps=60" -an -c:v libx264 -pix_fmt yuv420p -movflags +faststart $OUT/$2-slow-$3.mp4 && ls -la $OUT/$2-slow-$3.mp4 ;;
grid)
  n=$(python3 -c "import math;print(math.ceil($5*$6))"); rows=$(( (n + $7 - 1) / $7 ))
  ffmpeg -y -threads 2 -loglevel error -ss $4 -t $5 -i $OUT/$2.mp4 -vf "${8:+crop=$8,}scale=150:-2,fps=$6,tile=${7}x${rows}:padding=3:color=white" -frames:v 1 -q:v 5 $3 && ls -la $3 ;;
shutdown)
  xcrun simctl shutdown $SIM ;;
esac
