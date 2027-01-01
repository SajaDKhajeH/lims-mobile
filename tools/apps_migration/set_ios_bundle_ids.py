#!/usr/bin/env python3
"""Write the iOS bundle ids of the old iOS apps into tenants/<package>/tenant_config.json. One-time tool.

Input: the reviewed apps CSV (Export-MobileApplications.ps1). Rows used: Type=Student, Platform=Ios.
A row belongs to the tenant with the same CustomerId (academyCode). Nothing is guessed: a tenant
without a row gets no bundle id and cannot be built for iOS until somebody adds one.

A new app for an old one must keep its bundle id, or phones cannot update it.

  python tools/apps_migration/set_ios_bundle_ids.py --dry-run
  python tools/apps_migration/set_ios_bundle_ids.py

Standard library only.
"""
from __future__ import annotations

import argparse
import collections
import csv
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from build_system.build_tenant import IOS_BUNDLE_ID_RE  # noqa: E402


def ios_rows(apps_csv: Path) -> list[dict[str, str]]:
    with apps_csv.open(encoding="utf-8-sig", newline="") as f:
        rows = [{k: (v or "").strip() for k, v in row.items() if k} for row in csv.DictReader(f)]
    return [r for r in rows if (r["Type"], r["Platform"]) == ("Student", "Ios")]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--csv", type=Path, default=ROOT / "out" / "apps_migration" / "mobile-applications.csv")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    by_customer = collections.defaultdict(list)
    for row in ios_rows(args.csv):
        if row["CustomerId"]:
            by_customer[row["CustomerId"]].append(row["AppPackage"])

    written, without = 0, []
    for path in sorted((ROOT / "tenants").glob("*/tenant_config.json")):
        text = path.read_text(encoding="utf-8")
        config = json.loads(text)
        ids = by_customer.pop(config.get("academyCode", ""), [])
        if not ids:
            without.append(path.parent.name)
            continue
        if len(ids) > 1 or not IOS_BUNDLE_ID_RE.fullmatch(ids[0]):
            print(f"x {path.parent.name}: needs a decision: {', '.join(ids)}")
            return 1
        if "ios" in config:
            continue
        # Text, not a rewritten JSON: the rest of the file stays as it is.
        updated = re.sub(r"\n\}\s*$", ',\n  "ios": {\n    "bundleId": "%s"\n  }\n}\n' % ids[0], text)
        assert json.loads(updated) == {**config, "ios": {"bundleId": ids[0]}}, path
        if not args.dry_run:
            path.write_text(updated, encoding="utf-8", newline="\n")
        written += 1

    print(f"{written} bundle ids {'to write' if args.dry_run else 'written'}")
    print(f"{len(without)} tenants without an iOS app: {', '.join(without)}")
    print(f"{len(by_customer)} iOS apps without a tenant: {', '.join(i for ids in by_customer.values() for i in ids)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
