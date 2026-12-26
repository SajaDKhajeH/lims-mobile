#!/usr/bin/env python3
"""Create tenants/<package>/ for the migrated student Android apps. One-time migration tool.

Input: the reviewed apps CSV (Export-MobileApplications.ps1) and the icons in
out/icon/mipmap-<density>/<package>.png.

Rows used: Import=yes, Type=Student, Platform=Android. The portal address is not needed:
the app gets it from the server by CustomerId (academyCode).

Existing tenant folders are never changed. If any row has a problem, nothing is written.

  python tools/apps_migration/new_student_tenants.py --dry-run
  python tools/apps_migration/new_student_tenants.py

Standard library only.
"""
from __future__ import annotations

import argparse
import csv
import json
import re
import shutil
import struct
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# Same densities as ICON_DENSITIES in build_system/build_tenant.py, with the expected size.
ICON_SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
ICON_FILENAME = "ic_launcher.png"
PACKAGE_PATTERN = re.compile(r"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+")
CUSTOMER_ID_PATTERN = re.compile(r"[1-9][0-9]*")


def student_rows(apps_csv: Path) -> list[dict[str, str]]:
    with apps_csv.open(encoding="utf-8-sig", newline="") as f:
        rows = [{k: (v or "").strip() for k, v in row.items() if k} for row in csv.DictReader(f)]
    return [r for r in rows if (r["Import"], r["Type"], r["Platform"]) == ("yes", "Student", "Android")]


def png_size(path: Path) -> tuple[int, int] | None:
    with path.open("rb") as f:
        head = f.read(24)
    if len(head) < 24 or head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", head[16:24])


def icon_paths(icons_dir: Path, package: str) -> dict[str, Path]:
    return {density: icons_dir / f"mipmap-{density}" / f"{package}.png" for density in ICON_SIZES}


def problems_of(row: dict[str, str], icons_dir: Path) -> list[str]:
    problems = []
    if not PACKAGE_PATTERN.fullmatch(row["AppPackage"]):
        problems.append("invalid package")
    if not row["Title"]:
        problems.append("title is empty")
    if not CUSTOMER_ID_PATTERN.fullmatch(row["CustomerId"]):
        problems.append("CustomerId is missing or not a number")
    for density, path in icon_paths(icons_dir, row["AppPackage"]).items():
        size = ICON_SIZES[density]
        if not path.is_file():
            problems.append(f"icon {density} is missing")
        elif png_size(path) != (size, size):
            problems.append(f"icon {density} is not a {size}x{size} PNG")
    return problems


def tenant_config(row: dict[str, str]) -> dict:
    """Same shape as tenants/ir.nscom.afaqdemo.student/tenant_config.json."""
    return {
        "$schema": "../tenant_config.schema.json",
        "tenantId": row["AppPackage"],
        "applicationId": row["AppPackage"],
        "appName": row["Title"],
        "appType": "student",
        "appMode": "dedicated",
        "academyCode": row["CustomerId"],
        "bridge": {"tokenStorageKey": "access_token"},
        "android": {"signingProfile": "nscom"},
    }


def write_tenant(tenants_dir: Path, row: dict[str, str], icons_dir: Path) -> None:
    # Hidden folders are not tenants; the rename makes the folder appear complete.
    temporary = tenants_dir / f".{row['AppPackage']}.tmp"
    if temporary.exists():
        shutil.rmtree(temporary)
    for density, source in icon_paths(icons_dir, row["AppPackage"]).items():
        target = temporary / "icons" / f"mipmap-{density}"
        target.mkdir(parents=True)
        shutil.copyfile(source, target / ICON_FILENAME)
    text = json.dumps(tenant_config(row), ensure_ascii=False, indent=2) + "\n"
    (temporary / "tenant_config.json").write_text(text, encoding="utf-8", newline="\n")
    # Windows may briefly lock new files (antivirus, indexer).
    for attempt in range(10):
        try:
            temporary.rename(tenants_dir / row["AppPackage"])
            return
        except PermissionError:
            if attempt == 9:
                raise
            time.sleep(0.5)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--apps-csv", type=Path, default=ROOT / "out" / "apps_migration" / "mobile-applications.csv")
    parser.add_argument("--icons-dir", type=Path, default=ROOT / "out" / "icon")
    parser.add_argument("--tenants-dir", type=Path, default=ROOT / "tenants")
    parser.add_argument("--dry-run", action="store_true", help="check everything, write nothing")
    args = parser.parse_args(argv)

    rows = student_rows(args.apps_csv)
    # Packages differing only by case collide on Windows and in the lowercase deep link host.
    existing = {p.name.lower() for p in args.tenants_dir.iterdir() if p.is_dir()}
    new = [r for r in rows if r["AppPackage"].lower() not in existing]

    failed = False
    seen: set[str] = set()
    for row in new:
        problems = problems_of(row, args.icons_dir)
        if row["AppPackage"].lower() in seen:
            problems.append("duplicate package")
        seen.add(row["AppPackage"].lower())
        if problems:
            failed = True
            print(f"x {row['AppPackage']}: {'; '.join(problems)}", file=sys.stderr)
    if failed:
        print("Nothing was written. Fix the rows above first.", file=sys.stderr)
        return 1

    if not args.dry_run:
        for row in new:
            write_tenant(args.tenants_dir, row, args.icons_dir)
    print(f"{len(rows)} student Android apps: {len(rows) - len(new)} already have a tenant folder, "
          f"{len(new)} {'would be created' if args.dry_run else 'created'}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
