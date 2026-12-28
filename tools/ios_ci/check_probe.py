#!/usr/bin/env python3
"""Compares the results of probe.dart with what the app needs. Exit code 1 when something differs."""
import sys

path, bundle_id = sys.argv[1:]
runs = [[]]
for line in open(path, encoding="utf-8").read().splitlines():
    if line.startswith("---"):
        runs.append([])
    elif "=" in line:
        runs[-1].append(tuple(line.split("=", 1)))
while len(runs) < 3:
    runs.append([])
first, second, reinstalled = runs


def values(run, name):
    return [value for key, value in run if key == name]


pages = values(first, "page")
checks = {
    "the page knows it runs in the iOS app": values(first, "shell")[:1] == [f"iOS:{bundle_id}"],
    "the page can call the app": values(first, "bridge") == ["3"],
    "camera and microphone permissions are compiled in":
        values(first, "permission.camera") + values(first, "permission.microphone") == ["granted"] * 2,
    "a blob: file is saved": values(first, "blob.saved") == ["probe.txt"],
    "a link that no app opens keeps the page": values(first, "unknown.links") == ["page stayed"],
    "window.open of a portal page opens here": "/second" in pages,
    "location.replace adds no history": values(first, "second.history") == values(first, "third.history") != [],
    "a logout ends in a new WebView without history":
        "/login" in pages and "/" in pages[pages.index("/login"):] and values(first, "root.history")[-1:] == ["1"],
    "payment result with the bundle id as scheme": "success:PROBE-1" in values(first, "payment"),
    "payment result with lims://": "failed:PROBE-2" in values(first, "payment"),
    "a cookie with an expiry date survives closing the app": values(second, "cookie.persistent") == ["true"],
    "a logout deletes the saved session": values(second, "keychain.before") == ["null"],
    "a new installation has no old session": values(reinstalled, "keychain.before") == ["null"],
}
# Known differences or limits of the simulator: shown, never a failure.
notes = {
    "getUserMedia(audio)": values(first, "microphone"),
    "a cookie without an expiry date after closing the app": values(second, "cookie.session"),
}
for name, ok in checks.items():
    print(f"{'ok  ' if ok else 'FAIL'}  {name}")
for name, value in notes.items():
    print(f"note  {name}: {', '.join(value) or 'no answer'}")
sys.exit(0 if all(checks.values()) else 1)
