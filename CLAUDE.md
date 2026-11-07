# LIMS Student Mobile — Flutter multi-tenant WebView shell

Replaces 400+ Xamarin apps. One codebase; each APK = one tenant staged at build time.
Spec: `MIGRATION_SPEC.md`. Build system: `build_system/README.md`. CI: `.github/CICD.md`.

## Architecture
- `tenants/<applicationId>/` is the source of truth: `tenant_config.json` (schema in
  `tenants/tenant_config.schema.json`), `icons/mipmap-*/ic_launcher.png`, optional `branding/logo.png`.
  Firebase clients come from the shared pool `tenants/_shared/firebase/`.
- `appMode`: `dedicated` (fixed `web.baseUrl`) or `public` (user picks an academy via national code/QR).
- Flow: `SplashScreen` → `AppStartup` → `resolveStartupRoute` → `WebShellScreen` | `AcademyDiscoveryScreen`.
- `lib/core/` domain logic (tenant, academy, startup, storage, push) — no widgets.
- `lib/bridge/` WebView↔native: `JsBridge` (contract v2), `WebMediaPermissions` (getUserMedia).
- `lib/ui/` screens + `theme/` (tokens in `app_tokens.dart`); `lib/networking/` connectivity.
- `PortalTarget` = what the WebView loads and trusts (from config, or from the selected academy).

## Tech stack
Flutter 3.44.8 / Dart 3.12 · AGP 9.0.1 · Gradle 9.1.0 · Kotlin 2.3.20 · JDK 17 · NDK 28.2.13676358
flutter_inappwebview, flutter_secure_storage, mobile_scanner (bundled ML Kit), firebase_messaging,
permission_handler (pinned 12.x: 13.x needs SDK 37). Python 3.10+ stdlib-only build script.

## Commands
```bash
flutter analyze && flutter test                      # must pass before every commit
python build_system/build_tenant.py --tenants all --validate-only
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug   # dedicated
python build_system/build_tenant.py --tenants ir.nscom.lims.student --run --mode debug      # public
python build_system/build_tenant.py --tenants <id> --artifact apk --mode debug             # → out/<id>/
git checkout -- assets/tenant/tenant_config.json     # staging overwrites this tracked dev default
```
Always build through the script: it stages tenant files and applies the Maven mirror
(`dl.google.com` is blocked locally). Plain `flutter build` skips both.

## Code conventions (strict)
- RTL + `fa-IR` everywhere; user-facing strings are Persian. Never hard-code colors, radii or
  spacing in widgets — use `AppColors` / `AppRadii` / `AppSpacing` / theme.
- Keep decisions pure and unit-tested (e.g. `resolveStartupRoute`, `NationalCode`, `AcademyQrParser`,
  `WebMediaPermissions`); inject platform calls (requesters, clients, storage) for tests.
- Security: anything from the web (bridge calls, media permissions, navigation) is checked against
  `PortalTarget.isAllowedHost`; QR/lookup URLs against `PublicConfig.allowedDomains`. Never blanket-grant.
- Switching academy must clear token, cookies and web storage. Tokens live only in secure storage.
- Tenant config parsing must fail loudly (`TenantConfigException`); mirror new rules in
  `TenantConfig.fromJson`, `build_tenant.py` validation and the JSON schema.
- Never commit secrets: keystores, `cicd.rar`, `.env`, `local.properties`. Signing only via
  `SIGNING_<PROFILE>_*` env vars.
- Do not hand-edit generated/staged files: `android/tenant.properties`, `android/app/google-services.json`,
  `android/app/tenant_generated/`, `assets/branding/`.
- Comments explain *why*. Conventional Commits (`feat(scope): …`, `fix:`, `ci:`).

## Known gotchas
- `design-system-summary.md` (#009EAA, IRANYekan) conflicts with spec §2 (#2563EB, Vazirmatn);
  `app_tokens.dart` currently follows the spec. Resolve before changing theme code.
- `KotlinToolchains` build errors outside the script = corrupt `~/.gradle` jars; delete them.
