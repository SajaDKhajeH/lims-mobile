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
while len(runs) < 4:
    runs.append([])
first, second, ui, reinstalled = runs


def values(run, name):
    return [value for key, value in run if key == name]


def number(name):
    found = values(ui, name)
    return int(found[0]) if found else None


pages = values(first, "page")
header, gap = number("ui.header.before"), number("ui.gap")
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
    "the page can replace and delete a login cookie the app gave a date":
        values(first, "cookie.login.changed") == ["refresh_token=new"],
    "a login cookie without an expiry date survives closing the app":
        values(second, "cookie.login") == ["refresh_token=new"],
    "a logout deletes the saved session": values(second, "keychain.before") == ["null"],
    # The requests of the page can arrive in another order.
    "text typed on the keyboard reaches a form": "probe" in values(ui, "form.text"),
    # iOS puts a bar and the suggestions in between, 112 points on an iPhone 17. More would mean that the app
    # and WKWebView both made room for the keyboard.
    "the keyboard stands right below the field": gap is not None and 0 <= gap <= 130,
    "the top of the page stays in view while typing": header is not None and number("ui.header.typing") == header,
    "the page has its old place after typing": header is not None and number("ui.header.after") == header,
    "a file field opens the menu of iOS": values(ui, "ui.file.menu") not in ([], [""]),
    "a new installation has no old session": values(reinstalled, "keychain.before") == ["null"],
}
# Known differences or limits of the simulator: shown, never a failure.
notes = {
    "getUserMedia(audio)": values(first, "microphone"),
    "another cookie without an expiry date after closing the app": values(second, "cookie.session"),
    "field to keyboard, in points": values(ui, "ui.gap"),
    "page while typing (inner/visible height, offset, scroll)": values(ui, "form.viewport"),
    "menu of the file field": values(ui, "ui.file.menu"),
    # The simulator does not take the drag of the test for one from the edge. On an emulated iPhone
    # (vphone, iOS 27) a swipe from the right edge went back.
    "edge from which a swipe went back": values(ui, "ui.swipe.back"),
}
for name, ok in checks.items():
    print(f"{'ok  ' if ok else 'FAIL'}  {name}")
for name, value in notes.items():
    print(f"note  {name}: {', '.join(value) or 'no answer'}")
sys.exit(0 if all(checks.values()) else 1)
