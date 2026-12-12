#!/bin/bash
# Records the Simulator while the app launches, then lays the frames out on contact sheets,
# so motion can be reviewed frame by frame. Needs ffmpeg.
# usage: scripts/motion-capture.sh <simulator-id> <output-folder> <seconds> <frames-per-second> [launch args...]
# START=<seconds> skips the front of the recording (default 1.2, about when the app is launched).
set -uo pipefail
cd "$(dirname "$0")/.."
SIM=$1; OUT=$2; LENGTH=$3; FPS=$4; shift 4
mkdir -p "$OUT"; rm -f "$OUT"/sheet-*.png
xcrun simctl terminate "$SIM" jp.folog.app >/dev/null 2>&1
# A background job in a non-interactive shell ignores SIGINT, which the recorder needs to finish the file.
python3 -c 'import os,signal,sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' \
  xcrun simctl io "$SIM" recordVideo --codec h264 --force "$OUT/video.mov" >/dev/null 2>&1 &
REC=$!
sleep 1.5
launch_status=0
xcrun simctl launch "$SIM" jp.folog.app "$@" >/dev/null || launch_status=$?
if [ "$launch_status" -eq 0 ]; then sleep "$LENGTH"; fi
kill -INT "$REC" 2>/dev/null
for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$REC" 2>/dev/null || break; sleep 0.5; done
kill -9 "$REC" 2>/dev/null
wait "$REC" 2>/dev/null
[ "$launch_status" -eq 0 ] || exit "$launch_status"
# The recording has a variable frame rate, so frames are resampled before trimming.
ffmpeg -loglevel error -y -i "$OUT/video.mov" \
  -vf "fps=$FPS:start_time=0,trim=start=${START:-1.2},setpts=PTS-STARTPTS,scale=156:-1,tile=10x4" \
  -fps_mode passthrough "$OUT/sheet-%02d.png" || exit $?
ls "$OUT"
