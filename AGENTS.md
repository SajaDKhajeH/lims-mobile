# LIMS Student Mobile — Flutter multi-tenant WebView shell

Replaces 400+ Xamarin apps. One codebase; each APK = one tenant staged at build time.
Spec: `MIGRATION_SPEC.md`. Build system: `build_system/README.md`. CI: `.github/CICD.md`.

## Architecture
- `tenants/<applicationId>/` is the source of truth: `tenant_config.json` (schema in
  `tenants/tenant_config.schema.json`), `icons/mipmap-*/ic_launcher.png`, optional `branding/logo.png`.
- Firebase uses one shared Android SDK app, explicitly initialized before `runApp`.
  The background handler reuses the same helper/options per isolate. Five compile-time
  defines come from gitignored `firebase.local.json` (copy `firebase.example.json`);
  builder `--firebase-config PATH` passes `--dart-define-from-file` to build/run.
  `--validate-only` requires no Firebase settings. See `build_system/README.md`.
  Adding a package only changes Android `applicationId` (builder tenant property),
  plus normal tenant config/branding; reuse the same Firebase values without
  registering another app in Firebase Console. `FIREBASE_APP_ID` is the SDK app ID,
  not a package name. API-key Android restrictions and GMS/device behavior still
  require testing. Embedded defines are extractable from the APK, not server secrets.
- `appMode`: `dedicated` (one academy, `academyCode` = Next CustomerId) or `public` (user picks an academy via national code/QR).
- Flow: `SplashScreen` → `AppStartup` → `resolveStartupRoute` → `WebShellScreen` | `AcademyDiscoveryScreen`.
- `lib/core/` domain logic (tenant, academy, startup, storage, push) — no widgets.
- `lib/bridge/` WebView↔native: `JsBridge` (contract v3), `WebMediaPermissions` (getUserMedia),
  `PaymentResultDispatcher`. Payment return links
  `lims://<applicationId lowercase>/payment?status=&tracking=&session=&synced=` (sent by the portal's
  https receipt page when Finance's callback URL carries `App=<applicationId>`)
  → `core/payment/` → `nativepaymentresult` event / `payment.getPendingResult`. Results are unverified.
- `lib/ui/` screens + `theme/` (tokens in `app_tokens.dart`); `lib/networking/` connectivity.
- `PortalTarget` = what the WebView loads and trusts (from the server by `academyCode`, or from the selected academy).

## Portal address of dedicated apps
- **Never put a portal address in a tenant config or in the app**: academies change their domain. `PortalResolver`
  (`lib/core/portal/`) calls `GET {API_BASE_URL}/api/v1/mobile-application/portal-url?customerId=<academyCode>`
  (anonymous) on the splash and on every retry of the offline overlay.
- Address → used and saved. No answer → last saved address, else `PortalUnavailableScreen`. Explicit `data: null`
  ("no portal") → the saved address is forgotten. Only `https://<host>` is accepted, because that host gets the token.
- `API_BASE_URL` is required to build or run a dedicated tenant and must be a domain Novin owns, not an academy's.
  `DEV_PORTAL_URL` (debug) skips the server; use `--stage-only` and then `flutter run` (`Deploy-Local.md` §6).

## Push notifications
- Messaging sends FCM; the app never calls it. The **portal** registers the device through studentpanel
  (`POST /api/v1/notification/devices`), because only the portal has the student's access token. It gets the FCM token with
  `push.getToken` and registers again on the `nativepushtoken` event.
- Messaging gives a token to the user and tenant that registered it last (TASK-1539). Until the next login the token still
  belongs to the student who left, so `PushService.rotateToken` replaces it on logout and academy switch. Never hand out a token while a rotation is pending.
- A tap opens `data.callbackUrl` (https only; portal hosts in the WebView, others in the browser).
- The Firebase options must belong to the **same Firebase project** as the Messaging service account.

## File downloads
- `<a download href="blob:...">` (the portal's chat): a WebView cannot save it, so `lib/bridge/blob_download_script.dart`
  catches the click and sends the file in parts to `BlobDownloadReceiver` (`lib/core/download/`). `DownloadsChannel.kt`
  copies it to the Download folder: MediaStore on Android 10+, storage permission on older versions. Handlers `download.*` are
  internal, not part of the portal contract. Limit: 512 MB.
- An ordinary link to a file goes to the browser, which downloads it without the student's session. Educational files are
  such links: Education builds them from the institute's `DownloadBaseUrl` setting, normally not the portal's host.
- The script reads the blob with `fetch`, so a Content-Security-Policy on the portal must allow `blob:` in `connect-src`
  (`my.afaqdemo.nscom.ir` sends no policy, checked 2026-12-26).

## File uploads
- The portal uploads with `<input type="file">`: profile photo (`image/*`), chat media (`image/*,video/*`) and any chat file.
  The WebView plugin opens the chooser; `MainActivity` passes it through `CameraChooser.kt`, which asks for the camera
  permission and adds "take a photo / video". Without the permission the chooser opens without the camera.
- An input that takes any file gets no camera: with it, Android no longer opens the file browser directly.
- `CameraChooser` depends on two internals of flutter_inappwebview 6.1.5 (request code 1 and the shape of the chooser
  intent). Test a camera photo again after every update of the plugin.

## Pull-to-refresh
- Only on the portal pages listed in `lib/ui/shell/pull_to_refresh_policy.dart`: pages that only show data. A reload elsewhere
  would lose typed or selected data or repeat a payment step. A new portal page must be added to that list.
- The plugin needs a page that scrolls as a whole; pages with a fixed height have no pull-to-refresh.

## Update from the old Xamarin app
- `LegacyAppCleaner.kt` runs on every process start and deletes what the old app left: `LIMS_Student.db` (it has the student's
  password as plain text), `userinfo`, the `UserInfo` preferences, lesson files, the image cache and upload copies.
- Delete only names the old app is known to write, never a whole folder: Firebase, secure storage and the WebView share them.
- `LegacyAcademyHint.kt` runs before the cleaner and saves the old academy id and portal host (never credentials). The app does
  not use them yet: `docs/PLAN_ACADEMY_CARRY_OVER.md`. Do not remove it; after the cleanup nothing else knows the academy.
- Files the student saved, chat files, practice files and voice recordings are kept. Old source: `LIMS.AndroidApp.Student`.

## Environment traps (this machine)
- To test WebView behavior without the portal or a server (uploads, links, payment return): `docs/LOCAL_WEBVIEW_TEST.md`.
  Use a temporary AVD; `pixel_7_-_api_36` holds the user's own logged-in old app.
- `flutter build` hangs on `Resolving dependencies...` when `pubspec.yaml` is newer than `pubspec.lock` (a branch switch is
  enough) and the mirror `pub.flutter-io.cn` is down. Run `flutter pub get --offline`, then
  `touch pubspec.lock .dart_tool/package_config.json`. Use `--no-pub` for `analyze` and `test`.
- Do not run `flutter upgrade`: the project needs 3.44.8.
- Emulator `pixel_7_-_api_36` (Play Store image, SDK in `C:/Android/sdk`): start it with `-no-snapshot`. Its snapshot has an old
  clock, so every TLS call fails with `HandshakeException`.

## Tech stack
Flutter 3.44.8 / Dart 3.12 · AGP 9.0.1 · Gradle 9.1.0 · Kotlin 2.3.20 · JDK 17 · NDK 28.2.13676358
flutter_inappwebview, flutter_secure_storage, mobile_scanner (bundled ML Kit), firebase_messaging,
permission_handler (pinned 12.x: 13.x needs SDK 37). Python 3.10+ stdlib-only build script.

## External Project Paths
- React Portal: `../portal-student-react`
- ASP.NET Backend (Identity Service): `../../../services/identity`
- ASP.NET Backend (StudentPanel Service): `../../../services/studentpanel`

## Commands
```bash
flutter analyze && flutter test                      # must pass before every commit
python build_system/build_tenant.py --tenants all --validate-only
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug --api-base-url https://<studentpanel>   # dedicated
python build_system/build_tenant.py --tenants ir.nscom.lims.student --run --mode debug      # public
python build_system/build_tenant.py --tenants <id> --artifact apk --mode debug --api-base-url https://<studentpanel>             # → out/<id>/
git checkout -- assets/tenant/tenant_config.json     # staging overwrites this tracked dev default
