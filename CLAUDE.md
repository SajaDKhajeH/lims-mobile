# LIMS Student Mobile — Flutter multi-tenant WebView shell

Replaces 400+ Xamarin apps. One codebase; each APK (or iOS app) = one tenant staged at build time.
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
- `appMode`: `dedicated` (one academy, `academyCode` = Next CustomerId) or `public` (user picks an academy via national code/QR).
- Flow: `SplashScreen` → `AppStartup` → `resolveStartupRoute` → `WebShellScreen` | `AcademyDiscoveryScreen`.
  `resolveUpdateGate` puts `ForceUpdateScreen` first or adds the optional update dialog (`lib/ui/update/`).
- `lib/core/` domain logic (tenant, academy, startup, storage, push, `config/` build defines,
  `portal/` portal address, `update/` version check) — no widgets.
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
- Without network the portal page still loads from the WebView cache, but without data. `WebShellScreen` treats a page loaded
  offline as failed and loads it again when the network is back.
- The portal keeps the login in cookies and an app refresh token works once. `MainActivity.onPause` flushes the cookies,
  otherwise a token renewed just before the app is closed is lost and the student is signed out.
- `API_BASE_URL` is required to build or run a dedicated tenant and must be a domain Novin owns, not an academy's.
  `DEV_PORTAL_URL` (debug) skips the server; use `--stage-only` and then `flutter run` (`Deploy-Local.md` §6).

## Academy QR code (public app)
- One code serves both apps: `https://<Next portal>/?customerId=<id>&ac=<old academy code>`. The legacy portal draws it on its
  sign-in page (`NewLIMSNET/App_Code/PortalQRCodeImage.cs`); the old iOS app sends the whole text to `service.nscom.ir`
  (`LoginByBarcode`), which reads `ac`. Do not rename the two parameters.
- `QrAcademyResolver` asks `portal-url?customerId=`. An address from the server is stored as verified (`Academy.isVerified`)
  and may be outside `public.allowedDomains`; an address from the code itself may not.
- Codes printed before 2026-12-28 hold only the old code. This app cannot read them.

## National code (public app)
- `HttpAcademyLookupService` posts the code to `{API_BASE_URL}/api/v1/mobile-application/academies-by-national-code`. studentpanel
  gets the customers from identity and the portal addresses from customer. The code alone is enough, as in the old app (user
  decision, 2026-12-28). It must stay in the body, never in an address or a log.
- Only students that exist in identity with a national code are found. Others scan the QR code.

## Push notifications
- Messaging sends FCM; the app never calls it. The **portal** registers the device through studentpanel
  (`POST /api/v1/notification/devices`), because only the portal has the student's access token. It gets the FCM token with
  `push.getToken` and registers again on the `nativepushtoken` event.
- Messaging gives a token to the user and tenant that registered it last (TASK-1539). Until the next login the token still
  belongs to the student who left, so `PushService.rotateToken` replaces it on logout and academy switch. Never hand out a token while a rotation is pending.
- A tap opens `data.callbackUrl` (https only; portal hosts in the WebView, others in the browser).
- The Firebase options must belong to the **same Firebase project** as the Messaging service account.

## iOS
- Status, open decisions and what was only read, not tested: `docs/PLAN_IOS.md`. iOS builds need a Mac: `.github/workflows/build-ios.yml`.
- `ios.bundleId` of the tenant config is the app id on iOS (`TenantConfig.applicationId` returns it there): version check, payment
  link and `NativeShell.applicationId` use it. Never guess one: an update of an old app needs its old id. No hyphen, the portal refuses it.
- `ios/Flutter/Tenant.xcconfig` and `TenantIcon.appiconset` are staged per tenant and ignored by git; `TenantDefaults.xcconfig` is the fallback.
- WKWebView differs from Android (`lib/ui/shell/ios_web_view.dart`): it asks the app about **every** TLS certificate (answer null, never
  CANCEL), reports a cancelled load as an error, sends `window.open` without a target frame, and cannot clear its history, so
  `_replaceWebView` builds a new WebView after a logout.
- Firebase is optional on iOS: without `firebase.ios.local.json` the app runs with `NoPushMessaging`. On Android it stays required.
- iOS cannot route `lims://` by host. The app also accepts `<bundleId>://payment?...`; the portal must send it (`docs/frontend-requests/05-*`).
- iOS drops a cookie without an expiry date when the app is closed, and one of the portal's two token renewals
  (`authStorage.setTokens`) writes such cookies. `LoginCookieKeeper.swift` gives the login cookies a date as soon as they change.
- `StartupCleanup.swift` deletes the old app's data (password as plain text) and, on a new installation, the session the keychain kept.
- An animation over the WebView costs the main thread a lot on iOS. At full frame rate it kept WebKit from opening the portal on a
  busy phone, so `LoopingAnimation` moves only 15 times a second there. Keep that when you change the cover.
- The app is right to left, so a swipe from the **right** edge goes back.
- `tools/ios_ci/probe.dart` runs the real shell on a simulator with a local page. Extend it when WebView behavior changes.

## Links that leave the portal
- Links to other hosts open in another app through `openExternally` (`lib/ui/shell/external_links.dart`), never a bare `launchUrl`:
  if `shouldOverrideUrlLoading` throws, the plugin loads the link in the WebView and the portal is gone.
- The portal calls `window.open` after a server answer (online class, quiz). This needs `javaScriptCanOpenWindowsAutomatically`;
  keep `supportMultipleWindows` off, or the link does not reach `shouldOverrideUrlLoading`.
- `MainActivity.onCreate` drops the link of a restored activity. Otherwise an old payment result is delivered again.
- Only the `/pre-payment` payment returns to the app; registration and Limsa payments do not yet (`docs/frontend-requests/04-*`).

## Back button
- Order: open portal dialog, WebView history, double press to exit. The portal does not put dialogs in the history, so
  `lib/ui/shell/web_dialogs.dart` finds the top one by the class names and `data-state` of the portal's UI libraries and closes
  it. If the portal gets a new dialog component, add it there; until then back leaves the page, as before.
- Do not send Escape to the page without need: in the chat it closes the open conversation.

## Old WebView
- The portal's build needs Chromium 80 (`WebViewSupport.minimumVersion`). `AppStartup` reads the version from the user agent;
  an older one opens `OutdatedWebViewScreen` instead of a white page. An unknown version never blocks. If the portal raises its
  build target, raise this number too.
- On an old WebView the bootstrap script can run after the page's own scripts (seen on 69, not on 113), so `window.NativeShell` may be late.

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

## Portal look
- Native screens copy the portal's `@ui-kit/components` (its login page). Values and their source: `design-system-summary.md`;
  code: `lib/ui/theme/`. The new `/auth/*` pages of the portal use another library (`@uikit/core`) with other sizes.
- `LimsLoading` is the portal's loading animation. The same picture is Android's start screen (`drawable/lims_splash.xml`) and
  that of iOS (`LaunchImage.imageset`, shown by `LaunchScreen.storyboard`), so
  the wordmark must stay in the middle of the screen from the start to the portal. Android 8.1 to 11 has its own offset
  (`drawable/launch_content.xml`). After a change, record a cold start on Android 9 and on 12 or newer.
- The portal's `index.html` is empty until its scripts have run (2 to 5 s). `PageContentWatcher` asks the page, and the shell
  shows `LimsLoading` over the WebView until text is visible. `onLoadStop` is no use for this: it comes seconds later.
- In a widget test the animation never ends: call `reduceMotion()` (`test/support/fakes.dart`) before `pumpAndSettle`.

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

## Version check / forced update
- `PLAN_VERSION_CHECK.md` is the source of truth: section 0 has the status, section 3 the API contract, section 6 the
  Flutter work. `NEXT_SESSION.md` has the current status, open items and next steps of all app work. `services/customer`,
  `services/studentpanel` and the Flutter part are done and merged (`stage` / `dev`).
- Splash calls `GET {API_BASE_URL}/api/v1/mobile-application/version-check` (anonymous, fail-open). The splash waits
  3 s; a later answer is applied to the open app (`StartupResult.lateUpdate`).
  Defines `APP_BUILD_NUMBER` and `API_BASE_URL` come from `build_tenant.py` (`--api-base-url` / `$API_BASE_URL`,
  CI variable `API_BASE_URL` of the GitHub environment `stage` or `production`, see `.github/CICD.md`); without both no request is sent. A run opened by a payment deep link is
  never locked or interrupted.
- Never cover the open portal with an opaque route: Flutter then stops painting the WebView, and it stayed black afterwards
  (Android 14 emulator). `_openForceUpdate` uses `opaque: false`.
- `PLAN_APPS_MIGRATION_AND_BUILD.md`: one-time import of the old apps (`tools/apps_migration/`), release checklist,
  decisions (versions start at 3.0.0, iOS apps are not imported now).
- An application is identified by package **and** platform. Compare the base CI build number
  (`--dart-define=APP_BUILD_NUMBER`), never the installed versionCode: split APKs add 1000/2000 to it.
- The Next code must not depend on the legacy system or the LimsUpdater database.

## Environment traps (this machine)
- `test/web_shell_screen_test.dart` and `test/app_startup_test.dart` run the shell and the whole start with a fake WebView
  (`test/support/fake_web_view.dart`). They check the app's logic, not how Android's WebView behaves.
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
python build_system/build_tenant.py --tenants <id> --artifact ios-simulator --mode debug --api-base-url https://<studentpanel>   # Mac only
git checkout -- assets/tenant/tenant_config.json     # staging overwrites this tracked dev default
