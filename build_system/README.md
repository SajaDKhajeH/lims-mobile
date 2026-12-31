# Build system

`build_tenant.py` builds one signed Android artifact (or an iOS app, see below) per
tenant from this single Flutter codebase. It replaces the legacy WinForms `MobileAppSpecialMaker`, which
patched Xamarin sources in place.

## Tenant layout

```
tenants/
  tenant_config.schema.json        contract for every tenant_config.json
  <applicationId>/
    tenant_config.json             required (appMode: dedicated | public)
    icons/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png   required
    branding/                      optional, copied to assets/branding/
                                   (logo.png = splash logo; defaults to the xxxhdpi icon)
    icons/ios/icon.png             optional, iOS app icon, square, best 1024x1024
```

The folder name equals the `applicationId`, which is also how the legacy
`Icon/mipmap-*/<package>.png` files are named, so migration is a rename.
No Firebase values and no portal address belong in the tenant config.
`tools/apps_migration/new_student_tenants.py` created the migrated student tenants from the apps CSV.

## What gets injected per tenant

| Staged file | Consumed by |
|---|---|
| `assets/tenant/tenant_config.json` (tracked dev default) | `TenantManager` at runtime |
| `android/tenant.properties` (ignored) | `applicationId`, label, signing profile in Gradle |
| `android/app/tenant_generated/res/mipmap-*` (ignored) | Launcher icons (build-type res overlay) |
| `assets/branding/` (ignored except `.gitkeep`) | In-app branding |

## Shared defines (portal address and version check)

Every `flutter build` and `flutter run` started by the builder also gets (PLAN_VERSION_CHECK.md §2.5, §2.6):

| Define | Source | Meaning |
|---|---|---|
| `APP_VERSION` | `--version-name` / `$VERSION_NAME` (default `3.0.0`) | Shown on the splash |
| `APP_BUILD_NUMBER` | `--version-code` / `$VERSION_CODE` (default `1`) | Base build number `N` sent to the version check |
| `API_BASE_URL` | `--api-base-url` / `$API_BASE_URL` | Public studentpanel root, https, without `/api/v1` (same value as the portal's `VITE_STUDENT_BASE_URL`) |

The app compares `N`, never its installed versionCode: per-ABI APKs get `1000+N` / `2000+N`.
`API_BASE_URL` is one value for all tenants and must be a domain Novin owns. An invalid value stops the builder.

- **Dedicated tenants cannot be built or run without it**: the app asks this service for the current portal
  address of its `academyCode` (CustomerId). `--validate-only` and `--stage-only` work without it.
- Without it, or without `APP_BUILD_NUMBER` (e.g. a plain `flutter run`), there is no version check. A release
  build of a public tenant only prints a warning.

## Shared Firebase options

Copy tracked `firebase.example.json` to root `firebase.local.json` and replace
all placeholders with the shared Android Firebase SDK app's options. The local
file is gitignored; never commit actual values. It must be a JSON object with
exactly these five keys, all nonblank strings:

| Compile-time define | Meaning |
|---|---|
| `FIREBASE_API_KEY` | Firebase API key |
| `FIREBASE_APP_ID` | Firebase **SDK app ID**, shaped `1:<sender-id>:android:<hex-id>`; **not** the Android package/applicationId |
| `FIREBASE_MESSAGING_SENDER_ID` | Firebase messaging sender/project number |
| `FIREBASE_PROJECT_ID` | Firebase project ID |
| `FIREBASE_STORAGE_BUCKET` | Firebase Storage bucket name |

The builder defaults to root `firebase.local.json`; `--firebase-config PATH`
selects another local file (relative paths are resolved from the current working
directory). Staging, building and running fail early if the file is missing,
malformed, incomplete, blank, contains placeholders, or has a non-Android SDK
app ID. `--validate-only` validates tenants without reading any Firebase options.
Validation checks shape, not whether Firebase will accept the options.

Both `flutter build` and `flutter run` receive
`--dart-define-from-file=<absolute-config-path>`; the builder logs the path, never
the option values. Firebase options are not copied into assets or tenant files.
A stage-only invocation validates the file but does not bake defines into a later
Flutter invocation: prefer the builder's `--run`, or explicitly pass the same
`--dart-define-from-file` argument if invoking Flutter yourself.

Dart uses a central explicit initialization helper before `runApp`, constructing
`FirebaseOptions` from those five defines. The FCM background handler calls the
same helper in its own isolate; initialization state is isolate-local. All tenant
packages share this Firebase app/options set. A new app needs only a new Android
`applicationId` with respect to Firebase, supplied through the existing tenant
property staging. Do **not** create another Firebase Console app for every package;
still register the tenant in this repository and supply its config/icons/branding.

Check the API key's Android package/signing-certificate restrictions for every
shipping package and certificate: shared options do not bypass restrictions.
Test token acquisition, refresh, delivery and notification taps on real Android
devices with working Google Play services (GMS); offline validation cannot prove
FCM interoperability across packages. Embedded defines can be extracted from the
APK and are **not credential secrecy**. Keep server credentials out of the client
and enforce authorization in backend APIs and Firebase security rules.

## FCM runtime and delivery verification

- `lib/core/firebase/firebase_bootstrap.dart` owns the only `Firebase.initializeApp`
  call site, with an isolate-local cached future and explicit options. `main()`
  awaits it before registering the `@pragma('vm:entry-point')` background handler
  and calling `runApp`. The background handler reuses that bootstrap.
- `PushService` requests notification permission (including Android 13+
  `POST_NOTIFICATIONS`) and obtains the classic HTTP v1 registration token with
  `getToken()`. Registration failures are recorded in `lastError` and logged with
  their cause/stack; they do not prevent opening the portal on devices without GMS.
  The registration token itself is not logged. The existing `push.getToken` bridge
  can read the token for authenticated device registration.
- `StudentApplication` creates `lims_updates` with Android `IMPORTANCE_HIGH`,
  including process starts without an Activity. The manifest declares it as FCM's
  default notification channel. Users can still disable notifications or lower
  channel importance in system settings.
- For a visible delivery test, allow notifications, put the app in the background
  (do not force-stop), and send an HTTP v1 message with a `notification` title/body
  to its registration token. Use `android.notification.channel_id = lims_updates`.
  The sender needs an OAuth access token with messaging permission in the same
  Firebase project; never embed a service account or sender credentials in the app.
  A successful HTTP response alone is not proof of on-device display: inspect the
  notification tray as well. On Android, foreground messages are not automatically
  displayed as system notifications, and data-only messages do not create a UI.
- Runtime logs should contain `FirebaseBootstrap: initialized [DEFAULT], appId=...`
  matching the supplied SDK app ID, then `FCM registration token available`. Check
  authentication/API-key restrictions and network/GMS errors if registration fails;
  do not replace failures with a fabricated token. Delivery and cold background
  handling remain unverified until tested with an authorized HTTP v1 sender.

## Usage

```bash
# PR check: validate every tenant, build nothing, no Firebase file needed
TARGET_TENANTS=all python build_system/build_tenant.py --validate-only

# Release a subset (requires shared Firebase options and signing environment)
TARGET_TENANTS="ir.nscom.lims.student ir.mehreghlid.student" \
VERSION_NAME=3.0.0 VERSION_CODE=300 \
python build_system/build_tenant.py --artifact appbundle

# Local: stage one tenant without building (still validates shared options)
python build_system/build_tenant.py --tenants ir.nscom.lims.student --stage-only

# Optional options file override (also supported with --run)
python build_system/build_tenant.py --tenants ir.nscom.lims.student \
  --firebase-config /absolute/path/firebase.local.json --artifact apk --mode debug

# Standard-library build-tool regression tests (no Flutter/Firebase required)
python -m unittest discover -s build_system/tests -v
```

## iOS

A build needs a Mac with Xcode; staging and all tests also run on Windows and Linux.

```bash
# Debug app for a simulator
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --artifact ios-simulator --mode debug --api-base-url https://<studentpanel>
# Release app without signing: shows that it compiles, cannot be installed
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --artifact ios-unsigned --api-base-url https://<studentpanel>
# flutter run on a simulator
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --platform ios --mode debug --api-base-url https://<studentpanel>
# Which tenants have an iOS app
python build_system/build_tenant.py --tenants all --validate-only --platform ios
```

| Staged file (ignored) | Consumed by |
|---|---|
| `ios/Flutter/Tenant.xcconfig` | bundle id, name and icon set in Xcode |
| `ios/Runner/Assets.xcassets/TenantIcon.appiconset/` | app icon, 1024x1024 without transparency (`ios_icon.py`) |

- The tenant needs `ios.bundleId`. The output goes to `out/<bundleId>/`.
- Icon source: `icons/ios/icon.png`, else the 512-pixel file in `tenants/ir.nscom.lims.student/icons/` when it shows the same picture as
  the Android launcher icon, else that launcher icon (192 pixels, blurred, with a warning).
- Firebase: `firebase.ios.local.json`, the same five keys with the iOS SDK app id. Without the file the app has no notifications.
- `ios-unsigned` also writes an `.ipa`. Nobody can install it before it is signed (`docs/PLAN_IOS.md`), except on an emulated iPhone.

## Signing

Signing secrets are never read from the repo. Each tenant names an
`android.signingProfile` (default `nscom`). Gradle and the validator read:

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
stages config, applicationId, label, icons and logo, passes the shared Firebase
defines, and applies the Maven mirror that a plain `flutter run` lacks. The private
`GRADLE_USER_HOME` and read-only shared cache reuse remain scoped to this builder.

```bash
# Dedicated (one academy, opens its portal directly)
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug --api-base-url https://<studentpanel>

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

Why not use defines for tenant switching or create Gradle flavors: Android
applicationId, launcher label and icons are Gradle-level and cannot be switched
by a Dart define, and 400+ flavors would be unmaintainable. The tenant folder is
the source of truth for tenant identity; Firebase options are shared compile-time
inputs, independent of tenant staging.
