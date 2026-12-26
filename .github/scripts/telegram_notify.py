#!/usr/bin/env python3
"""Send the CI build result (and the built APKs) to a Telegram chat/channel.

    python .github/scripts/telegram_notify.py success   # summary + every out/**/*.apk
    python .github/scripts/telegram_notify.py failure   # short failure notice

Env: TELEGRAM_BOT_TOKEN, TELEGRAM_CHAT_ID (GitHub secrets), BUILD_STARTED (epoch
seconds), BUILD_MODE, plus the standard GITHUB_* variables. Missing Telegram
secrets are a warning, not an error, so forks and fresh repos still go green.

Standard library + curl only. The bot token is passed to curl on stdin, never
on the command line, so it cannot leak through the process list or logs.
"""

from __future__ import annotations

import glob
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = ROOT / "out"
BOT_API_UPLOAD_LIMIT = 50 * 1024 * 1024  # Telegram Bot API sendDocument limit
TEXT_LIMIT = 4096
CAPTION_LIMIT = 1024


def env(name: str, default: str = "") -> str:
    return os.environ.get(name, default).strip()


def telegram(method: str, fields: dict[str, str], document: Path | None = None) -> None:
    url = f"https://api.telegram.org/bot{env('TELEGRAM_BOT_TOKEN')}/{method}"
    cmd = ["curl", "--silent", "--show-error", "--fail-with-body",
           "--retry", "3", "--retry-delay", "5", "--max-time", "600",
           "--config", "-"]
    for key, value in fields.items():
        cmd += ["--form-string", f"{key}={value}"]  # --form-string: no @/< file magic
    if document is not None:
        cmd += ["--form", f"document=@{document}"]
    proc = subprocess.run(cmd, input=f'url = "{url}"\n', capture_output=True, text=True)
    if proc.returncode != 0:
        detail = (proc.stdout or proc.stderr).strip().replace(env("TELEGRAM_BOT_TOKEN"), "***")
        raise RuntimeError(f"Telegram {method} failed: {detail}")


def tenant_label(tenant_id: str) -> str:
    """'<appName> · <mode>' from tenants/<id>/tenant_config.json, so a dedicated
    APK is recognisable in the chat. Empty if the config cannot be read."""
    try:
        config = json.loads((ROOT / "tenants" / tenant_id / "tenant_config.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return ""
    return f"{config.get('appName', '')} · {config.get('appMode', 'dedicated')}".strip(" ·")


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout.strip()


def load_results() -> tuple[list[str], str]:
    """Per-tenant lines from out/build_report-<artifact>.json, plus 'version (code)'."""
    lines, version = [], ""
    for path in sorted(glob.glob(str(OUT_DIR / "build_report-*.json"))):
        kind = Path(path).stem.removeprefix("build_report-")
        report = json.loads(Path(path).read_text(encoding="utf-8"))
        version = f"{report['versionName']} ({report['versionCode']})"
        for r in report["results"]:
            icon = "✅" if r["status"] == "ok" else "❌"
            label = tenant_label(r["tenant_id"])
            label = f" ({label})" if label else ""
            lines.append(f"{icon} {r['tenant_id']}{label} [{kind}] {r['status']} in {fmt_duration(r['seconds'])}")
    return lines, version


def fmt_duration(seconds: float) -> str:
    minutes, secs = divmod(int(seconds), 60)
    return f"{minutes}m {secs:02d}s" if minutes else f"{secs}s"


def truncate(text: str, limit: int) -> str:
    return text if len(text) <= limit else text[: limit - 1] + "…"


def main(status: str) -> int:
    if not env("TELEGRAM_BOT_TOKEN") or not env("TELEGRAM_CHAT_ID"):
        print("::warning::TELEGRAM_BOT_TOKEN / TELEGRAM_CHAT_ID not set; skipping Telegram.")
        return 0

    started = int(env("BUILD_STARTED", "0") or 0)
    duration = fmt_duration(time.time() - started) if started else "n/a"
    run_url = f"{env('GITHUB_SERVER_URL')}/{env('GITHUB_REPOSITORY')}/actions/runs/{env('GITHUB_RUN_ID')}"
    commit_msg = truncate(git("log", "-1", "--pretty=%B") or "(unknown)", 700)
    short_sha = git("rev-parse", "--short", "HEAD") or env("GITHUB_SHA")[:7]
    tenant_lines, version = load_results()

    header = "✅ Android build succeeded" if status == "success" else "❌ Android build FAILED"
    parts = [
        header,
        "",
        f"Repo: {env('GITHUB_REPOSITORY')}",
        f"{env('GITHUB_REF_TYPE', 'ref').capitalize()}: {env('GITHUB_REF_NAME')}",
        f"Trigger: {env('GITHUB_EVENT_NAME')} by {env('GITHUB_ACTOR')}",
        f"Commit: {short_sha}",
        commit_msg,
        "",
        f"Tenants: {env('TARGET_TENANTS')}",
    ]
    parts += tenant_lines
    if version:
        parts.append(f"Version: {version}  Mode: {env('BUILD_MODE') or 'n/a'}  Env: {env('APP_ENVIRONMENT') or 'n/a'}")
    parts += [f"Duration: {duration}", "", f"Run: {run_url}"]

    chat_id = env("TELEGRAM_CHAT_ID")
    telegram("sendMessage", {
        "chat_id": chat_id,
        "text": truncate("\n".join(parts), TEXT_LIMIT),
        "disable_web_page_preview": "true",
    })

    if status != "success":
        return 0

    apks = sorted(OUT_DIR.glob("*/*.apk"))
    if not apks:
        print("No APKs in out/ (AAB-only build); nothing to upload.")
    for apk in apks:
        size = apk.stat().st_size
        if size > BOT_API_UPLOAD_LIMIT:
            telegram("sendMessage", {
                "chat_id": chat_id,
                "text": f"⚠️ {apk.name} is {size / 1048576:.1f} MB, over the 50 MB Bot API limit. "
                        f"Download it from the run artifacts:\n{run_url}",
            })
            continue
        print(f"Uploading {apk.name} ({size / 1048576:.1f} MB)")
        telegram("sendDocument", {
            "chat_id": chat_id,
            "caption": truncate(
                f"{apk.parent.name}\n{tenant_label(apk.parent.name)}\n"
                f"{version} {env('BUILD_MODE')} {env('APP_ENVIRONMENT')}\n{short_sha} @ {env('GITHUB_REF_NAME')}",
                CAPTION_LIMIT),
        }, document=apk)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("success", "failure"):
        raise SystemExit("usage: telegram_notify.py success|failure")
    try:
        sys.exit(main(sys.argv[1]))
    except RuntimeError as exc:
        print(f"::error::{exc}")
        sys.exit(1)
