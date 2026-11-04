# Build system

`build_tenant.py` builds one signed Android artifact per tenant from this single
Flutter codebase. It replaces the legacy WinForms `MobileAppSpecialMaker`, which
patched Xamarin sources in place.

## Tenant layout

```
tenants/
  tenant_config.schema.json        contract for every tenant_config.json
  _shared/firebase/                legacy shared google-services*.json (multi-client)
  <applicationId>/
    tenant_config.json             required (appMode: dedicated | public)
    icons/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png   required
    google-services.json           optional, overrides the shared pool
    branding/                      optional, copied to assets/branding/
                                   (logo.png = splash logo; defaults to the xxxhdpi icon)
```

The folder name equals the `applicationId`, which is also how the legacy
`Icon/mipmap-*/<package>.png` files are named, so migration is a rename.

## What gets injected per tenant

| Staged file (gitignored)                    | Consumed by                         |
|---------------------------------------------|-------------------------------------|
| `assets/tenant/tenant_config.json`          | `TenantManager` at runtime          |
| `android/tenant.properties`                 | `applicationId`, label, signing profile in Gradle |
| `android/app/google-services.json`          | google-services Gradle plugin       |
| `android/app/tenant_generated/res/mipmap-*` | Launcher icons (build-type res overlay) |
| `assets/branding/`                          | In-app branding                     |

## Usage

```bash
# PR check: validate every tenant, build nothing
TARGET_TENANTS=all python build_system/build_tenant.py --validate-only

# Release a subset
TARGET_TENANTS="ir.nscom.lims.student ir.mehreghlid.student" \
VERSION_NAME=3.0.0 VERSION_CODE=300 \
python build_system/build_tenant.py --artifact appbundle

# Local: stage one tenant, then flutter run
python build_system/build_tenant.py --tenants ir.nscom.lims.student --stage-only
```

## Signing

Secrets are never read from the repo. Each tenant names a `android.signingProfile`
(default `nscom`). Gradle and the validator read:

```
SIGNING_<PROFILE>_STORE_FILE
SIGNING_<PROFILE>_STORE_PASSWORD
SIGNING_<PROFILE>_KEY_ALIAS
SIGNING_<PROFILE>_KEY_PASSWORD
```

Release builds fail validation if these are missing.

Output goes to `out/<applicationId>/` and `out/build_report.json`.

## Local development: switching tenant / mode

The mode (`dedicated` | `public`) is part of each tenant's `tenant_config.json`,
so switching mode means switching tenant. Always go through the script: it
stages config, applicationId, label, icons, logo and Firebase together, and
applies the Maven mirror that a plain `flutter run` lacks.

```bash
# Dedicated (one academy, opens its portal directly)
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug

# Public (academy discovery: national code / QR)
python build_system/build_tenant.py --tenants ir.nscom.lims.student --run --mode debug

# Build + install instead of flutter run
python build_system/build_tenant.py --tenants <tenantId> --artifact apk --mode debug
adb install -r out/<tenantId>/<tenantId>-<version>-debug.apk
```

Each tenant has its own applicationId, so dedicated and public builds install
side by side on one device.

Public mode remembers the chosen academy. To see discovery again, use
"تغییر آموزشگاه" or `adb shell pm clear ir.nscom.lims.student`.

Staging rewrites the tracked dev default `assets/tenant/tenant_config.json`.
Restore it before committing: `git checkout -- assets/tenant/tenant_config.json`.

Why not `--dart-define` or Gradle flavors: applicationId, launcher label/icons
and google-services.json are Gradle-level and cannot be switched by a Dart
define, and 400+ flavors would be unmaintainable. The tenant folder is the
single source of truth; the script is the switch.
