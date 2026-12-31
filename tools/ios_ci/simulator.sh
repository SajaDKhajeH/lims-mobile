#!/usr/bin/env bash
# Starts an iPhone simulator of the newest installed iOS and prints its id.
set -euo pipefail
udid="$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
found = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    if match:
        version = (int(match[1]), int(match[2]))
        found += [(version, d["name"], d["udid"]) for d in devices if re.fullmatch(r"iPhone \d+", d["name"])]
if not found:
    sys.exit("no iPhone simulator is installed")
version, name, udid = max(found)
print("Simulator: %s, iOS %d.%d" % (name, *version), file=sys.stderr)
print(udid)
')"
# Otherwise typing in a test does not show the keyboard of iOS.
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$udid" 1>&2 || true
xcrun simctl bootstatus "$udid" -b 1>&2
# A new simulator is busy with its own data for minutes. An app is then so slow that the portal can time out.
for _ in {1..48}; do
  load="$(sysctl -n vm.loadavg | cut -d ' ' -f 2)"
  echo "Load of the Mac: $load" >&2
  [[ "${load%.*}" -lt 50 ]] && break
  sleep 10
done
echo "$udid"
