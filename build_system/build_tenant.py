#!/usr/bin/env python3
"""Selective multi-tenant build for the Flutter student shell.

Builds one signed artifact per requested tenant from a single codebase.

    # Validate only (fast, no Flutter needed). Run this on every PR.
    TARGET_TENANTS=all python build_system/build_tenant.py --validate-only

    # Build a subset
    python build_system/build_tenant.py \
        --tenants ir.nscom.lims.student,ir.mehreghlid.student \
        --version-name 3.0.0 --version-code 300

    # Stage a tenant and flutter run it locally (dedicated tenants also need API_BASE_URL)
    python build_system/build_tenant.py --tenants ir.nscom.lims.student --run --mode debug

    # The public studentpanel root, shared by all tenants: portal address lookup (required for
    # dedicated tenants) and version check (PLAN_VERSION_CHECK.md)
    API_BASE_URL=https://<studentpanel host> python build_system/build_tenant.py --tenants all

    # Unsigned test build (no keystore needed)
    python build_system/build_tenant.py --tenants ir.nscom.lims.student --artifact apk --mode debug

    # iOS, on a Mac only (see "iOS" in build_system/README.md)
    python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --artifact ios-simulator --mode debug
    python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --artifact ios-unsigned

Every flutter command goes through run_flutter(), which applies the Maven
mirror init script (build_system/gradle/maven-mirrors.init.gradle.kts) via a
private GRADLE_USER_HOME. Do not call flutter build directly on networks where
dl.google.com is blocked.

Pipeline per tenant:
    1. validate   tenant schema, folder == applicationId, icons; shared Firebase
                  options are required only for staging, building or running
    2. stage      assets/tenant/tenant_config.json, android/tenant.properties,
                  launcher icons, branding (no Firebase options in assets);
                  iOS instead of the Android files: ios/Flutter/Tenant.xcconfig, TenantIcon
    3. build      flutter build <apk|appbundle> --<release|debug>  (with Maven mirror)
    4. collect    out/<applicationId>/<applicationId>-<version>.<ext>

Exit code is non-zero if any requested tenant failed. A JSON report is written
to out/build_report.json for the CI job summary.

Standard library only (Python 3.10+), so CI agents need no pip install.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
import zipfile
from dataclasses import dataclass, field
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ios_icon import IconError, difference, make_ios_icon, png_size  # noqa: E402

# --------------------------------------------------------------------------
# Paths
# --------------------------------------------------------------------------
ROOT = Path(__file__).resolve().parent.parent
TENANTS_DIR = ROOT / "tenants"
DEFAULT_FIREBASE_CONFIG = ROOT / "firebase.local.json"
DEFAULT_IOS_FIREBASE_CONFIG = ROOT / "firebase.ios.local.json"
OUT_DIR = ROOT / "out"

STAGED_TENANT_CONFIG = ROOT / "assets" / "tenant" / "tenant_config.json"
STAGED_BRANDING_DIR = ROOT / "assets" / "branding"
STAGED_TENANT_PROPERTIES = ROOT / "android" / "tenant.properties"
STAGED_RES_DIR = ROOT / "android" / "app" / "tenant_generated" / "res"
STAGED_IOS_XCCONFIG = ROOT / "ios" / "Flutter" / "Tenant.xcconfig"
STAGED_IOS_ICON_DIR = ROOT / "ios" / "Runner" / "Assets.xcassets" / "TenantIcon.appiconset"

# Maven mirror wiring. Google Maven (dl.google.com) is unreachable from our
# network, so every flutter invocation runs Gradle with a private user home
# whose init.d/ holds the mirror init script. This is the per-build equivalent
# of `gradle -I <script>`: flutter build/run cannot forward -I to Gradle.
MIRROR_INIT_SCRIPT = ROOT / "build_system" / "gradle" / "maven-mirrors.init.gradle.kts"
PRIVATE_GRADLE_HOME = ROOT / "build_system" / ".gradle-home"
SHARED_GRADLE_CACHE = Path.home() / ".gradle" / "caches"

# Launcher icon densities required for every tenant. Matches the legacy
# MobileAppSpecialMaker Icon/mipmap-* layout, so icons migrate 1:1.
ICON_DENSITIES = ("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi")
ICON_FILENAME = "ic_launcher.png"

# 512x512 icons of all student apps, named by Android package. The launcher icons
# above are at most 192 pixels, too small for the 1024 pixels iOS needs. A few files
# hold the logo of another academy, so an icon is used only when it looks like the
# launcher icon. The same picture differs by 7 at most, another one by 19 or more
# (measured on 135 tenants, 2026-12-28).
ICON_LIBRARY_DIR = TENANTS_DIR / "ir.nscom.lims.student" / "icons"
MAX_ICON_DIFFERENCE = 12
IOS_ICON_FILENAME = "icon-1024.png"

ANDROID_ARTIFACTS = ("apk", "appbundle")
# ios-simulator: debug app for the simulator. ios-unsigned: release app for a real
# iPhone, also as an .ipa; it cannot be installed before somebody signs it.
IOS_ARTIFACTS = ("ios-simulator", "ios-unsigned")

APPLICATION_ID_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$")
# No hyphen, although Apple allows it: the portal and Identity refuse such an app id.
IOS_BUNDLE_ID_RE = re.compile(r"[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+")
HEX_COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")
SIGNING_FIELDS = ("STORE_FILE", "STORE_PASSWORD", "KEY_ALIAS", "KEY_PASSWORD")
FIREBASE_FIELDS = (
    "FIREBASE_API_KEY",
    "FIREBASE_APP_ID",
    "FIREBASE_MESSAGING_SENDER_ID",
    "FIREBASE_PROJECT_ID",
    "FIREBASE_STORAGE_BUCKET",
)
# This is the Firebase SDK app ID, NOT the tenant's Android applicationId.
FIREBASE_ANDROID_APP_ID_RE = re.compile(r"1:[0-9]+:android:[0-9a-fA-F]+")
FIREBASE_IOS_APP_ID_RE = re.compile(r"1:[0-9]+:ios:[0-9a-fA-F]+")
FIREBASE_PLACEHOLDER_RE = re.compile(
    r"placeholder|replace|change[ _-]?me|todo|your[ _-]|example|<|>|\$\{|^x{3,}$",
    re.IGNORECASE,
)


# --------------------------------------------------------------------------
# Model
# --------------------------------------------------------------------------
@dataclass
class Tenant:
    tenant_id: str
    path: Path
    config: dict = field(default_factory=dict)

    @property
    def application_id(self) -> str:
        return self.config.get("applicationId", "")

    @property
    def ios_bundle_id(self) -> str:
        return self.config.get("ios", {}).get("bundleId", "")

    @property
    def signing_profile(self) -> str:
        return self.config.get("android", {}).get("signingProfile", "nscom")


@dataclass
class TenantResult:
    tenant_id: str
    status: str = "pending"  # ok | invalid | failed | skipped
    errors: list[str] = field(default_factory=list)
    artifact: str | None = None
    seconds: float = 0.0


class TenantError(Exception):
    """A tenant-scoped failure. The loop records it and moves to the next tenant."""


# --------------------------------------------------------------------------
# Tenant discovery / selection
# --------------------------------------------------------------------------
def discover_tenants() -> list[str]:
    """Every folder under tenants/ that is not internal (`_shared`, ...)."""
    return sorted(
        p.name for p in TENANTS_DIR.iterdir()
        if p.is_dir() and not p.name.startswith(("_", "."))
    )


def resolve_targets(raw: str | None) -> list[str]:
    """Parse --tenants / TARGET_TENANTS: 'all', or comma/space/newline separated ids."""
    if not raw or not raw.strip():
        raise SystemExit("No tenants requested. Pass --tenants or set TARGET_TENANTS ('all' for every tenant).")
    available = discover_tenants()
    if raw.strip().lower() == "all":
        return available

    requested = list(dict.fromkeys(t for t in re.split(r"[,\s]+", raw.strip()) if t))
    unknown = [t for t in requested if t not in available]
    if unknown:
        raise SystemExit(f"Unknown tenant(s): {', '.join(unknown)}. No folder under {TENANTS_DIR}.")
    return requested


# --------------------------------------------------------------------------
# Firebase: one shared options file, passed to Flutter without logging values
# --------------------------------------------------------------------------
def validate_firebase_config(path: Path, platform: str = "android") -> None:
    """Check compile-time options without exposing their contents in diagnostics."""
    if not path.is_file():
        raise TenantError(
            "Firebase options file is missing. Copy firebase.example.json to "
            "firebase.local.json and fill in all five values, or pass --firebase-config PATH."
        )
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError):
        # Parser/OS exceptions can include source text; never echo them.
        raise TenantError("Firebase options file must be readable UTF-8 JSON.") from None
    if not isinstance(data, dict):
        raise TenantError("Firebase options file must contain a JSON object.")
    if set(data) != set(FIREBASE_FIELDS):
        raise TenantError(
            "Firebase options file must contain exactly these five keys: "
            + ", ".join(FIREBASE_FIELDS)
        )
    for key in FIREBASE_FIELDS:
        value = data[key]
        if not isinstance(value, str) or not value.strip():
            raise TenantError(f"Firebase option {key} must be a nonblank string.")
        if value != value.strip() or FIREBASE_PLACEHOLDER_RE.search(value):
            raise TenantError(f"Firebase option {key} contains a placeholder or surrounding whitespace.")
    if platform == "ios":
        if not FIREBASE_IOS_APP_ID_RE.fullmatch(data["FIREBASE_APP_ID"]):
            raise TenantError(
                "Firebase option FIREBASE_APP_ID must be an iOS Firebase SDK app ID "
                "(1:<sender-id>:ios:<hex-id>), not a bundle ID or the Android one."
            )
    elif not FIREBASE_ANDROID_APP_ID_RE.fullmatch(data["FIREBASE_APP_ID"]):
        raise TenantError(
            "Firebase option FIREBASE_APP_ID must be an Android Firebase SDK app ID "
            "(1:<sender-id>:android:<hex-id>), not an Android package name."
        )


# --------------------------------------------------------------------------
# 1. Validation
# --------------------------------------------------------------------------
def load_tenant(tenant_id: str) -> Tenant:
    path = TENANTS_DIR / tenant_id
    config_path = path / "tenant_config.json"
    if not config_path.exists():
        raise TenantError("tenant_config.json is missing")
    try:
        config = json.loads(config_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise TenantError(f"tenant_config.json is not valid JSON: {exc}") from exc
    return Tenant(tenant_id=tenant_id, path=path, config=config)


def validate_tenant(tenant: Tenant, *, require_signing: bool, platform: str = "android") -> list[str]:
    """Returns every problem found (not just the first) so one CI run surfaces all fixes."""
    c = tenant.config
    errors: list[str] = []

    app_mode = c.get("appMode", "dedicated")
    required = ["tenantId", "applicationId", "appName", "appType"]
    if app_mode == "dedicated":
        required.append("academyCode")
    for key in required:
        if not isinstance(c.get(key), str) or not c[key].strip():
            errors.append(f'"{key}" is missing or empty')

    if c.get("tenantId") and c["tenantId"] != tenant.tenant_id:
        errors.append(f'"tenantId" ({c["tenantId"]}) must equal folder name ({tenant.tenant_id})')
    if tenant.application_id and not APPLICATION_ID_RE.match(tenant.application_id):
        errors.append(f'"applicationId" is not a valid Android id: {tenant.application_id}')
    if "ios" in c:
        ios = c["ios"]
        bundle_id = ios.get("bundleId") if isinstance(ios, dict) else None
        if not isinstance(bundle_id, str) or not IOS_BUNDLE_ID_RE.fullmatch(bundle_id):
            errors.append(f'"ios.bundleId" is not a valid bundle id: {bundle_id}')
    elif platform == "ios":
        errors.append('"ios.bundleId" is missing: this tenant has no iOS app yet')
    if c.get("appType") not in (None, "student", "parent"):
        errors.append('"appType" must be "student" or "parent"')

    # Mode-specific rules (MIGRATION_SPEC.md §1); mirrors TenantConfig.fromJson.
    if app_mode == "dedicated":
        if str(c.get("academyCode", "")).startswith("TODO"):
            errors.append('"academyCode" is still a TODO placeholder')
        elif c.get("academyCode") and not re.fullmatch(r"[1-9][0-9]*", str(c["academyCode"])):
            errors.append('"academyCode" must be the numeric CustomerId')
        if "baseUrl" in c.get("web", {}):
            errors.append('"web.baseUrl" is not supported: the app gets the portal address from the server')
    elif app_mode == "public":
        public = c.get("public")
        if not isinstance(public, dict):
            errors.append('public tenants need a "public" section')
        else:
            domains = [d for d in public.get("allowedDomains", []) if isinstance(d, str) and d.strip()]
            if not domains:
                errors.append('"public.allowedDomains" must list at least one domain')
    else:
        errors.append(f'"appMode" must be "dedicated" or "public", got {app_mode!r}')

    color = c.get("branding", {}).get("primaryColor")
    if color is not None and not HEX_COLOR_RE.match(color):
        errors.append(f'"branding.primaryColor" must be #RRGGBB, got {color}')

    # Assets
    for density in ICON_DENSITIES:
        icon = tenant.path / "icons" / f"mipmap-{density}" / ICON_FILENAME
        if not icon.is_file():
            errors.append(f"missing icon: {icon.relative_to(ROOT)}")

    # Signing (only when we are about to produce a release artifact)
    if require_signing:
        profile = tenant.signing_profile.upper()
        missing = [f"SIGNING_{profile}_{f}" for f in SIGNING_FIELDS if not os.environ.get(f"SIGNING_{profile}_{f}")]
        if missing:
            errors.append(f"missing signing env vars: {', '.join(missing)}")
        store = os.environ.get(f"SIGNING_{profile}_STORE_FILE")
        if store and not Path(store).is_file():
            errors.append(f"keystore not found: {store}")

    return errors


# --------------------------------------------------------------------------
# 2. Staging (inject the tenant into the shared project)
# --------------------------------------------------------------------------
def reset_dir(path: Path) -> None:
    if path.exists():
        shutil.rmtree(path)
    path.mkdir(parents=True)


def write_properties(path: Path, values: dict[str, str]) -> None:
    # Gradle reads this file as UTF-8 (see android/app/build.gradle.kts), so
    # Persian app names are written as-is. Escape only what .properties needs.
    def esc(v: str) -> str:
        return v.replace("\\", "\\\\").replace("\n", "\\n").replace("=", "\\=").replace(":", "\\:")

    lines = ["# Generated by build_system/build_tenant.py. Do not edit or commit."]
    lines += [f"{k}={esc(v)}" for k, v in values.items()]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def ios_icon_source(tenant: Tenant) -> Path:
    """The tenant's own icons/ios/icon.png (best 1024x1024), else the library, else the launcher icon."""
    own = tenant.path / "icons" / "ios" / "icon.png"
    if own.is_file():
        return own
    launcher = tenant.path / "icons" / "mipmap-xxxhdpi" / ICON_FILENAME
    library = ICON_LIBRARY_DIR / f"{tenant.application_id}.png"
    try:
        width, height = png_size(library)
        if width == height and width >= 512:
            if difference(library, launcher) <= MAX_ICON_DIFFERENCE:
                return library
            print(f"    ! {library.relative_to(ROOT).as_posix()} is another picture than the launcher icon: not used")
    except (OSError, IconError):
        pass
    print("    ! no icon of 512 pixels or more: the iOS icon will be blurred (add icons/ios/icon.png)")
    return launcher


def stage_ios(tenant: Tenant) -> None:
    name = tenant.config["appName"]
    # In an xcconfig `//` starts a comment and `$(` a variable.
    if "//" in name or "$" in name or "\n" in name:
        raise TenantError(f'"appName" cannot be used on iOS: {name!r}')
    STAGED_IOS_XCCONFIG.write_text(
        "// Generated by build_system/build_tenant.py. Do not edit or commit.\n"
        f"TENANT_BUNDLE_ID = {tenant.ios_bundle_id}\n"
        f"TENANT_APP_NAME = {name}\n"
        "TENANT_APP_ICON = TenantIcon\n",
        encoding="utf-8",
    )
    reset_dir(STAGED_IOS_ICON_DIR)
    source = ios_icon_source(tenant)
    try:
        make_ios_icon(source, STAGED_IOS_ICON_DIR / IOS_ICON_FILENAME)
    except IconError as exc:
        raise TenantError(f"{source.relative_to(ROOT)}: {exc}") from None
    (STAGED_IOS_ICON_DIR / "Contents.json").write_text(json.dumps({
        "images": [{"filename": IOS_ICON_FILENAME, "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2), encoding="utf-8")


def stage_android(tenant: Tenant) -> None:
    # applicationId / label / signing profile for Gradle.
    write_properties(STAGED_TENANT_PROPERTIES, {
        "applicationId": tenant.application_id,
        "appName": tenant.config["appName"],
        "signingProfile": tenant.signing_profile,
    })

    # Launcher icons into the build-type res overlay.
    reset_dir(STAGED_RES_DIR)
    for density in ICON_DENSITIES:
        dest = STAGED_RES_DIR / f"mipmap-{density}"
        dest.mkdir(parents=True)
        shutil.copy2(tenant.path / "icons" / f"mipmap-{density}" / ICON_FILENAME, dest / ICON_FILENAME)


def stage_tenant(tenant: Tenant, platform: str = "android") -> None:
    # Runtime config consumed by TenantManager.
    STAGED_TENANT_CONFIG.write_text(
        json.dumps(tenant.config, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    if platform == "ios":
        stage_ios(tenant)
    else:
        stage_android(tenant)

    # Optional in-app branding (logo, splash art). Cleared so nothing leaks
    # from the previous tenant in the loop.
    reset_dir(STAGED_BRANDING_DIR)
    (STAGED_BRANDING_DIR / ".gitkeep").touch()
    branding_src = tenant.path / "branding"
    if branding_src.is_dir():
        shutil.copytree(branding_src, STAGED_BRANDING_DIR, dirs_exist_ok=True)

    # Splash / discovery logo (lib/ui/widgets/tenant_logo.dart). Falls back to
    # the tenant's xxxhdpi launcher icon so every tenant gets its own logo
    # without extra assets.
    logo = STAGED_BRANDING_DIR / "logo.png"
    if not logo.exists():
        shutil.copy2(tenant.path / "icons" / "mipmap-xxxhdpi" / ICON_FILENAME, logo)


# --------------------------------------------------------------------------
# Shared compile-time defines (PLAN_VERSION_CHECK.md §2.5, §2.6)
# --------------------------------------------------------------------------
def normalize_api_base_url(raw: str | None) -> str:
    """'' when unset; otherwise an absolute https URL without query, fragment or trailing slash."""
    value = (raw or "").strip()
    if not value:
        return ""
    if not re.fullmatch(r"https://[^/?#\s]+(/[^?#\s]*)?", value):
        raise ValueError("API_BASE_URL must be an absolute https URL without query or fragment "
                         "(the studentpanel root, without /api/v1)")
    return value.rstrip("/")


def firebase_defines(args: argparse.Namespace) -> list[str]:
    """Empty for an iOS build without Firebase: the app then runs without notifications."""
    return [f"--dart-define-from-file={args.firebase_config}"] if args.firebase_config else []


def app_defines(args: argparse.Namespace) -> list[str]:
    """--dart-define flags every build and run gets.

    APP_BUILD_NUMBER is the base build number N. Per-ABI APKs get versionCode
    1000+N / 2000+N from Flutter, so the app must compare N, never its versionCode.
    """
    defines = [
        f"--dart-define=APP_VERSION={args.version_name}",
        f"--dart-define=APP_BUILD_NUMBER={args.version_code}",
    ]
    if args.api_base_url:
        defines.append(f"--dart-define=API_BASE_URL={args.api_base_url}")
    return defines


# --------------------------------------------------------------------------
# 3 + 4. Build and collect
# --------------------------------------------------------------------------
def flutter_executable() -> str:
    exe = shutil.which("flutter") or shutil.which("flutter.bat")
    if not exe:
        raise SystemExit("flutter not found on PATH")
    return exe


def gradle_environment() -> dict[str, str]:
    """Environment for flutter subprocesses: private Gradle home with the mirror init script.

    - GRADLE_USER_HOME scopes the init script to builds started by this
      script; the developer's ~/.gradle and other projects are untouched.
    - GRADLE_RO_DEP_CACHE reuses artifacts already in ~/.gradle/caches
      (read-only), so the private home does not re-download them.
    """
    if not MIRROR_INIT_SCRIPT.is_file():
        raise SystemExit(f"Mirror init script missing: {MIRROR_INIT_SCRIPT}")
    init_d = PRIVATE_GRADLE_HOME / "init.d"
    init_d.mkdir(parents=True, exist_ok=True)
    shutil.copy2(MIRROR_INIT_SCRIPT, init_d / MIRROR_INIT_SCRIPT.name)

    env = os.environ.copy()
    env["GRADLE_USER_HOME"] = str(PRIVATE_GRADLE_HOME)
    if (SHARED_GRADLE_CACHE / "modules-2").is_dir():
        env.setdefault("GRADLE_RO_DEP_CACHE", str(SHARED_GRADLE_CACHE))
    return env


def run_flutter(flutter_args: list[str], *, log_path: Path | None = None) -> int:
    """Single entry point for every flutter command this script runs.

    Always applies the Maven mirror init script via gradle_environment().
    With log_path the output is captured; without it the command is
    interactive (used by --run).
    """
    cmd = [flutter_executable(), *flutter_args]
    env = gradle_environment()
    if log_path is None:
        return subprocess.run(cmd, cwd=ROOT, env=env).returncode
    log_path.parent.mkdir(parents=True, exist_ok=True)
    with log_path.open("w", encoding="utf-8") as log:
        log.write(f"$ {' '.join(cmd)}\n# GRADLE_USER_HOME={env['GRADLE_USER_HOME']}\n\n")
        log.flush()
        return subprocess.run(cmd, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT).returncode


# flutter --target-platform value -> ABI name used in split APK file names.
TARGET_PLATFORM_ABIS = {
    "android-arm": "armeabi-v7a",
    "android-arm64": "arm64-v8a",
    "android-x64": "x86_64",
}


def write_ipa(app: Path, target: Path) -> None:
    """An .ipa is a zip with the app in Payload/. ZipFile.write keeps the execute permission."""
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in sorted(app.rglob("*")):
            archive.write(path, Path("Payload", app.name) / path.relative_to(app))


def build_ios(tenant: Tenant, args: argparse.Namespace) -> list[Path]:
    simulator = args.artifact == "ios-simulator"
    flutter_args = [
        "build", "ios", f"--{args.mode}",
        *(["--simulator"] if simulator else ["--no-codesign"]),
        f"--build-name={args.version_name}",
        f"--build-number={args.version_code}",
        *app_defines(args),
        *firebase_defines(args),
    ]
    tenant_out = OUT_DIR / tenant.ios_bundle_id
    if args.obfuscate and args.mode == "release":
        flutter_args += ["--obfuscate", f"--split-debug-info={tenant_out / 'symbols'}"]

    log_path = tenant_out / "build.log"
    exit_code = run_flutter(flutter_args, log_path=log_path)
    if exit_code != 0:
        raise TenantError(f"flutter build failed (exit {exit_code}), see {log_path.relative_to(ROOT)}")

    app = ROOT / "build" / "ios" / ("iphonesimulator" if simulator else "iphoneos") / "Runner.app"
    if not app.is_dir():
        raise TenantError(f"build succeeded but artifact not found at {app}")
    final = tenant_out / f"{tenant.ios_bundle_id}-{args.version_name}-{args.artifact}.app"
    if final.exists():
        shutil.rmtree(final)
    # Frameworks inside the app can hold symbolic links.
    shutil.copytree(app, final, symlinks=True)
    if simulator:
        return [final]
    ipa = final.with_suffix(".ipa")
    write_ipa(app, ipa)
    return [final, ipa]


def build_tenant(tenant: Tenant, args: argparse.Namespace) -> list[Path]:
    if args.platform == "ios":
        return build_ios(tenant, args)
    flutter_args = [
        "build", args.artifact, f"--{args.mode}",
        f"--build-name={args.version_name}",
        f"--build-number={args.version_code}",
        *app_defines(args),
        *firebase_defines(args),
    ]
    if args.target_platforms:
        flutter_args.append(f"--target-platform={args.target_platforms}")
    split = args.split_per_abi and args.artifact == "apk"
    if split:
        flutter_args.append("--split-per-abi")
    if args.obfuscate and args.mode == "release":
        flutter_args += ["--obfuscate", f"--split-debug-info={OUT_DIR / tenant.application_id / 'symbols'}"]

    tenant_out = OUT_DIR / tenant.application_id
    # Drop same-type artifacts of an earlier run (e.g. a universal APK next to
    # new split APKs). Only this type: CI builds apk and appbundle back to back.
    for stale in tenant_out.glob("*.apk" if args.artifact == "apk" else "*.aab"):
        stale.unlink()

    log_path = tenant_out / "build.log"
    exit_code = run_flutter(flutter_args, log_path=log_path)
    if exit_code != 0:
        raise TenantError(f"flutter build failed (exit {exit_code}), see {log_path.relative_to(ROOT)}")

    apk_dir = ROOT / "build" / "app" / "outputs" / "flutter-apk"
    if split:
        platforms = (args.target_platforms or ",".join(TARGET_PLATFORM_ABIS)).split(",")
        produced = {f"-{TARGET_PLATFORM_ABIS[p.strip()]}": apk_dir / f"app-{TARGET_PLATFORM_ABIS[p.strip()]}-{args.mode}.apk"
                    for p in platforms}
    elif args.artifact == "apk":
        produced = {"": apk_dir / f"app-{args.mode}.apk"}
    else:
        produced = {"": ROOT / "build" / "app" / "outputs" / "bundle" / args.mode / f"app-{args.mode}.aab"}

    suffix = "" if args.mode == "release" else f"-{args.mode}"
    finals = []
    for abi, path in produced.items():
        if not path.exists():
            raise TenantError(f"build succeeded but artifact not found at {path}")
        final = tenant_out / f"{tenant.application_id}-{args.version_name}{abi}{suffix}{path.suffix}"
        shutil.copy2(path, final)
        finals.append(final)
    return finals


# --------------------------------------------------------------------------
# Main loop
# --------------------------------------------------------------------------
def parse_args(argv: list[str]) -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--tenants", default=os.environ.get("TARGET_TENANTS"),
                   help="'all' or comma-separated tenant ids. Defaults to $TARGET_TENANTS.")
    p.add_argument("--version-name", default=os.environ.get("VERSION_NAME", "3.0.0"))
    p.add_argument("--version-code", type=int, default=int(os.environ.get("VERSION_CODE", "1")))
    p.add_argument("--api-base-url", default=os.environ.get("API_BASE_URL", ""),
                   help="Public studentpanel root, e.g. https://host (no /api/v1). Defaults to $API_BASE_URL. "
                        "Required to build or run dedicated tenants, which ask it for their portal address. "
                        "Empty: the app does not check for updates.")
    p.add_argument("--artifact", choices=(*ANDROID_ARTIFACTS, *IOS_ARTIFACTS), default="appbundle")
    p.add_argument("--platform", choices=("android", "ios"),
                   help="Only needed with --stage-only, --run and --validate-only; a build takes it from --artifact.")
    p.add_argument("--mode", choices=("release", "debug"), default="release",
                   help="Build mode. Release requires SIGNING_<PROFILE>_* env vars; debug does not.")
    p.add_argument("--firebase-config", type=Path,
                   help="Shared Firebase options JSON. Defaults to root/firebase.local.json "
                        "(iOS: root/firebase.ios.local.json, and without it an app without notifications); "
                        "not needed for --validate-only.")
    p.add_argument("--validate-only", action="store_true", help="Validate tenants, build nothing.")
    p.add_argument("--stage-only", action="store_true",
                   help="Validate and stage a single tenant without building.")
    p.add_argument("--run", action="store_true",
                   help="Stage a single tenant and `flutter run` it (with the Maven mirror applied).")
    p.add_argument("--fail-fast", action="store_true", help="Stop at the first failing tenant.")
    p.add_argument("--obfuscate", action="store_true", help="Dart obfuscation with split debug info.")
    p.add_argument("--split-per-abi", action="store_true",
                   help="APK only: one APK per ABI (about a third of the universal APK size).")
    p.add_argument("--target-platforms", default=os.environ.get("TARGET_PLATFORMS", ""),
                   help="Comma-separated: android-arm,android-arm64,android-x64. Default: all three.")
    args = p.parse_args(argv)
    artifact_platform = "ios" if args.artifact in IOS_ARTIFACTS else "android"
    builds = not (args.validate_only or args.stage_only or args.run)
    if args.platform is None:
        args.platform = artifact_platform
    elif builds and args.platform != artifact_platform:
        p.error(f"--artifact {args.artifact} is not for --platform {args.platform}")
    if args.artifact == "ios-simulator" and builds and args.mode != "debug":
        p.error("--artifact ios-simulator needs --mode debug: Flutter has no release build for the simulator")
    if args.firebase_config is not None:
        args.firebase_config = args.firebase_config.resolve()
    elif args.platform == "android":
        args.firebase_config = DEFAULT_FIREBASE_CONFIG.resolve()
    elif DEFAULT_IOS_FIREBASE_CONFIG.is_file():
        args.firebase_config = DEFAULT_IOS_FIREBASE_CONFIG.resolve()
    if args.version_code < 1:
        p.error("--version-code must be a positive integer")
    try:
        args.api_base_url = normalize_api_base_url(args.api_base_url)
    except ValueError as exc:
        p.error(str(exc))
    unknown = [t for t in args.target_platforms.split(",") if t.strip() and t.strip() not in TARGET_PLATFORM_ABIS]
    if unknown:
        p.error(f"unknown --target-platforms: {', '.join(unknown)}")
    return args


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    targets = resolve_targets(args.tenants)
    if (args.stage_only or args.run) and len(targets) != 1:
        raise SystemExit("--stage-only/--run need exactly one tenant")

    building = not (args.validate_only or args.stage_only or args.run)
    require_signing = building and args.mode == "release" and args.platform == "android"
    if not args.validate_only and args.firebase_config is None:
        print("! firebase.ios.local.json is missing: this iOS app has no notifications")
    elif not args.validate_only:
        try:
            validate_firebase_config(args.firebase_config, args.platform)
        except TenantError as exc:
            raise SystemExit(str(exc)) from None

    if building and args.mode == "release" and not args.api_base_url:
        print("! API_BASE_URL is empty: this release build will never check for updates "
              "(set it, or pass --api-base-url)")

    print(f"Tenants requested: {len(targets)}  mode: "
          f"{'validate' if args.validate_only else 'stage' if args.stage_only else 'run' if args.run else f'{args.artifact} ({args.mode})'}")
    OUT_DIR.mkdir(exist_ok=True)
    results: list[TenantResult] = []

    for i, tenant_id in enumerate(targets, start=1):
        result = TenantResult(tenant_id)
        results.append(result)
        started = time.monotonic()
        print(f"[{i}/{len(targets)}] {tenant_id}")
        try:
            tenant = load_tenant(tenant_id)
            errors = validate_tenant(tenant, require_signing=require_signing, platform=args.platform)
            if (building or args.run) and tenant.config.get("appMode", "dedicated") == "dedicated" \
                    and not args.api_base_url:
                errors.append("API_BASE_URL is empty: a dedicated app could not find its portal "
                              "(set it, or pass --api-base-url)")
            if errors:
                result.status, result.errors = "invalid", errors
            elif args.validate_only:
                result.status = "ok"
            else:
                stage_tenant(tenant, args.platform)
                if building:
                    result.artifact = ", ".join(
                        p.relative_to(ROOT).as_posix() for p in build_tenant(tenant, args))
                elif args.run:
                    exit_code = run_flutter(["run", f"--{args.mode}", *app_defines(args),
                                             *firebase_defines(args)])
                    if exit_code != 0:
                        raise TenantError(f"flutter run exited with {exit_code}")
                result.status = "ok"
        except TenantError as exc:
            result.status, result.errors = "failed", [str(exc)]
        result.seconds = round(time.monotonic() - started, 1)

        for err in result.errors:
            print(f"    x {err}")
        print(f"    -> {result.status} ({result.seconds}s)" + (f" {result.artifact}" if result.artifact else ""))

        if args.fail_fast and result.status != "ok":
            for remaining in targets[i:]:
                results.append(TenantResult(remaining, status="skipped"))
            break

    report = {
        "versionName": args.version_name,
        "versionCode": args.version_code,
        "results": [r.__dict__ for r in results],
    }
    (OUT_DIR / "build_report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")

    ok = sum(r.status == "ok" for r in results)
    print(f"\n{ok}/{len(results)} tenants ok. Report: {(OUT_DIR / 'build_report.json').relative_to(ROOT)}")
    return 0 if ok == len(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
