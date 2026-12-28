#!/usr/bin/env bash
# Installs an app on the simulator, starts it and takes pictures of its first minute.
#   screenshots.sh <simulator id> <Runner.app> <bundle id> <output folder>
set -euo pipefail
udid="$1" app="$2" bundle_id="$3" out="$4"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
xcrun simctl uninstall "$udid" "$bundle_id" || true
xcrun simctl install "$udid" "$app"
xcrun simctl launch --terminate-running-process --stdout="$out/app.log" --stderr="$out/app-errors.log" "$udid" "$bundle_id"
waited=0
for second in 2 15 40 75; do
  sleep $((second - waited))
  waited=$second
  xcrun simctl io "$udid" screenshot "$out/start-${second}s.png"
done
# Fails when the app is no longer running.
xcrun simctl spawn "$udid" launchctl list | grep -F "$bundle_id"
xcrun simctl terminate "$udid" "$bundle_id"
