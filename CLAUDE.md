# LIMS Student Mobile — Flutter multi-tenant WebView shell

Replaces 400+ Xamarin apps. One codebase; each APK = one tenant staged at build time.
Spec: `MIGRATION_SPEC.md`. Build system: `build_system/README.md`. CI: `.github/CICD.md`.

## Architecture
- `tenants/<applicationId>/` is the source of truth: `tenant_config.json` (schema in
  `tenants/tenant_config.schema.json`), `icons/mipmap-*/ic_launcher.png`, optional `branding/logo.png`.
- Firebase uses one shared Android SDK app, explicitly initialized before `runApp`;
  the background handler reuses the same options/helper per isolate. The five defines
  come from gitignored root `firebase.local.json` (copy `firebase.example.json`);
  builder `--firebase-config PATH` overrides it and passes `--dart-define-from-file`
  to build/run. `--validate-only` needs no Firebase config. See `build_system/README.md`.
  A new tenant needs its Android `applicationId`, config and branding, not a new
  Firebase Console package registration. `FIREBASE_APP_ID` is the SDK app ID, not a package.
  API-key Android restrictions and real device/GMS behavior require validation;
  embedded defines are not credential secrecy.
- `appMode`: `dedicated` (fixed `web.baseUrl`) or `public` (user picks an academy via national code/QR).
- Flow: `SplashScreen` → `AppStartup` → `resolveStartupRoute` → `WebShellScreen` | `AcademyDiscoveryScreen`.
  `resolveUpdateGate` puts `ForceUpdateScreen` first or adds the optional update dialog (`lib/ui/update/`).
- `lib/core/` domain logic (tenant, academy, startup, storage, push, `config/` build defines,
  `update/` version check) — no widgets.
- `lib/bridge/` WebView↔native: `JsBridge` (contract v3), `WebMediaPermissions` (getUserMedia),
  `PaymentResultDispatcher`. Payment return links
  `lims://<applicationId lowercase>/payment?status=&tracking=&session=&synced=` (sent by the portal's
  https receipt page when Finance's callback URL carries `App=<applicationId>`)
  → `core/payment/` → `nativepaymentresult` event / `payment.getPendingResult`. Results are unverified.
- `lib/ui/` screens + `theme/` (tokens in `app_tokens.dart`); `lib/networking/` connectivity.
- `PortalTarget` = what the WebView loads and trusts (from config, or from the selected academy).

## Version check / forced update
- `PLAN_VERSION_CHECK.md` is the source of truth: section 0 has the status, section 3 the API contract, section 6 the
  Flutter work. `NEXT_SESSION.md` has the prompt for each remaining step. `services/customer` is done and merged.
  `services/studentpanel` is done on branch `feat/mobile-application-version-check`: read that branch, not `stage`,
  until it is merged. The Flutter part is on this repo's branch of the same name.
- Splash calls `GET {API_BASE_URL}/api/v1/mobile-application/version-check` (anonymous, 3 s budget, fail-open).
  Defines `APP_BUILD_NUMBER` and `API_BASE_URL` come from `build_tenant.py` (`--api-base-url` / `$API_BASE_URL`,
  CI repository variable `API_BASE_URL`); without both no request is sent. A run opened by a payment deep link is
  never locked or interrupted.
- `PLAN_APPS_MIGRATION_AND_BUILD.md`: one-time import of the old apps (`tools/apps_migration/`), release checklist,
  decisions (versions start at 3.0.0, iOS apps are not imported now).
- An application is identified by package **and** platform. Compare the base CI build number
  (`--dart-define=APP_BUILD_NUMBER`), never the installed versionCode: split APKs add 1000/2000 to it.
- The Next code must not depend on the legacy system or the LimsUpdater database.

## Tech stack
Flutter 3.44.8 / Dart 3.12 · AGP 9.0.1 · Gradle 9.1.0 · Kotlin 2.3.20 · JDK 17 · NDK 28.2.13676358
flutter_inappwebview, flutter_secure_storage, mobile_scanner (bundled ML Kit), firebase_messaging,
permission_handler (pinned 12.x: 13.x needs SDK 37). Python 3.10+ stdlib-only build script.

## External Project Paths
- React Portal: `../portal-student-react/Student`
- ASP.NET Backend (Identity Service): `../../../services/identity`
- ASP.NET Backend (StudentPanel Service): `../../../services/studentpanel`

## Commands
```bash
flutter analyze && flutter test                      # must pass before every commit
python build_system/build_tenant.py --tenants all --validate-only
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug   # dedicated
python build_system/build_tenant.py --tenants ir.nscom.lims.student --run --mode debug      # public
python build_system/build_tenant.py --tenants <id> --artifact apk --mode debug             # → out/<id>/
git checkout -- assets/tenant/tenant_config.json     # staging overwrites this tracked dev default
