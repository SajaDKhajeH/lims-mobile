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
