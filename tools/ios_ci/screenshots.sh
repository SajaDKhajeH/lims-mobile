#!/usr/bin/env bash
# Installs an app on the simulator, starts it and takes pictures of its first minute and a video of the start.
#   screenshots.sh <simulator id> <Runner.app> <bundle id> <output folder>
set -euo pipefail
udid="$1" app="$2" bundle_id="$3" out="$4"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
xcrun simctl uninstall "$udid" "$bundle_id" || true
xcrun simctl install "$udid" "$app"
# The video shows whether the logo jumps between the start screen of iOS and the splash of the app.
set -m # Otherwise a background command of a script ignores the interrupt that ends the video.
xcrun simctl io "$udid" recordVideo --codec=h264 --force "$out/start.mov" 2> "$out/video.log" &
video=$!
set +m
sleep 3
xcrun simctl launch --terminate-running-process --stdout="$out/app.log" --stderr="$out/app-errors.log" "$udid" "$bundle_id"
waited=0
for second in 2 15 40 75; do
  sleep $((second - waited))
  waited=$second
  xcrun simctl io "$udid" screenshot "$out/start-${second}s.png"
  # The video file is complete only after an interrupt. Without a video the pictures still count.
  if [[ $second == 15 ]]; then
    kill -INT "$video" || true
    for _ in {1..10}; do kill -0 "$video" 2> /dev/null || break; sleep 1; done
    kill -KILL "$video" 2> /dev/null || true
  fi
done
# Fails when the app is no longer running.
xcrun simctl spawn "$udid" launchctl list | grep -F "$bundle_id"
xcrun simctl terminate "$udid" "$bundle_id"
