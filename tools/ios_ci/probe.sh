#!/usr/bin/env bash
# Builds probe.dart, runs it on the simulator and checks how WKWebView behaves with the shell.
# The tenant must be staged already (build_tenant.py --stage-only --platform ios, or a build).
#   probe.sh <simulator id> <bundle id> <output folder>
set -euo pipefail
udid="$1" bundle_id="$2"
mkdir -p "$3"
out="$(cd "$3" && pwd)"
work="$(mktemp -d)"
results="$work/results.txt"
touch "$results"
trap 'cp "$results" "$out/results.txt"; rm -rf "$work"' EXIT

# A certificate for this run only.
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost" -addext "extendedKeyUsage=serverAuth" \
  -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null

flutter build ios --simulator --debug --no-pub -t tools/ios_ci/probe.dart "--dart-define=PROBE_DIR=$work"
xcrun simctl uninstall "$udid" "$bundle_id" || true
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app
xcrun simctl privacy "$udid" grant microphone "$bundle_id"
xcrun simctl privacy "$udid" grant camera "$bundle_id"

wait_for() { # <pattern> <seconds>, only in the current run (after the last --- line)
  for ((i = 0; i < $2; i++)); do
    awk '/^---/ { text = "" } { text = text $0 "\n" } END { printf "%s", text }' "$results" | grep -E "$1" > /dev/null && return 0
    sleep 1
  done
  echo "! nothing like '$1' after $2 seconds"
}

xcrun simctl launch "$udid" "$bundle_id"
wait_for '^finished=' 90 # the new WebView after the logout
wait_for '^payment=.*PROBE-2' 30
xcrun simctl io "$udid" screenshot "$out/probe.png"

# In the background, closed for good and opened again: which login data is still there?
xcrun simctl launch "$udid" com.apple.Preferences
sleep 5
xcrun simctl terminate "$udid" "$bundle_id"
echo '--- second run' >> "$results"
xcrun simctl launch "$udid" "$bundle_id"
wait_for '^finished=' 40

# Fingers and keyboard. A failure shows up as missing results in the check at the end.
echo '--- ui test' >> "$results"
ruby -e 'require "xcodeproj"' 2> /dev/null || gem install --user-install --no-document xcodeproj
ruby tools/ios_ci/ui_test.rb "$work" > "$out/ui-test.log" 2>&1 \
  && TEST_RUNNER_BUNDLE_ID="$bundle_id" TEST_RUNNER_RESULTS="$results" TEST_RUNNER_OUT="$out" \
    xcodebuild test -project "$work/UiTest.xcodeproj" -scheme UiTest -destination "id=$udid" \
    -parallel-testing-enabled NO -derivedDataPath "$work/ui-test" >> "$out/ui-test.log" 2>&1 \
  || { echo '! the UI test failed'; tail -n 80 "$out/ui-test.log"; }

# Deleted and installed again: the keychain keeps the token, the app must not.
xcrun simctl uninstall "$udid" "$bundle_id"
xcrun simctl install "$udid" build/ios/iphonesimulator/Runner.app
echo '--- new installation' >> "$results"
xcrun simctl launch "$udid" "$bundle_id"
wait_for '^keychain.before=' 40
xcrun simctl terminate "$udid" "$bundle_id" || true

python3 tools/ios_ci/check_probe.py "$results" "$bundle_id"
