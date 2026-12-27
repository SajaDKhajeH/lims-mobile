# Multi-Tenant Flutter Migration Spec (LIMS Student Mobile)

## 1. Overview & Architecture
This application serves 400+ language academies and 200k+ students. It replaces the legacy Xamarin.Android app with a modern Flutter hybrid container (InAppWebView + Native Shell) embedding the responsive Next.js/React portal (`asp.net 8` backend).

### Tenant Modes
The application supports two operating modes dictated by `tenant_config.json`:
1. **Dedicated Tenant (is_public: false)**:
   - Distributed as an independent APK/AAB in Cafe Bazaar per academy with custom package name, app label, and branded icons.
   - Flow: **Native Splash Screen** -> Direct to Academy's portal URL in InAppWebView.
2. **Public Tenant (is_public: true - ir.nscom.lims.student)**:
   - General app published for all students.
   - Flow: **Native Splash Screen** -> Check local storage for previously selected academy.
     - If Academy selected: Direct to saved Academy portal.
     - If First Run / No Academy: Route to **Academy Discovery Screen** (National Code Lookup or QR Scanner).
     - Allows "Switch Academy" from an in-app native drawer or settings sheet.

---

## 2. Design System & Theme Alignment
The native Flutter screens (Splash, Academy Discovery, Offline Screen) MUST strictly follow the web portal's design tokens (defined in `design-system-summary.md`):
- **Font Family**: Vazirmatn (`fa-IR` typography, RTL directionality).
- **Brand Colors**:
  - Primary: `#00909B` (Teal, portal primary scale 600)
  - Secondary/Accent: `#009EAA`
  - Background: `#FFFFFF` (light only, like the portal; system bars are white with dark icons)
  - Surface: `#FFFFFF`
  - Text Primary: `#181D27`
  - Text Secondary: `#535862` / Tertiary: `#A4A7AE`
  - Border: `#E9EAEB`
  - Error: `#DC3545` / Success: `#38CB89` / Warning: `#FFC107` / Info: `#00A0D0`
- **Border Radius**: 12px (Smooth modern cards and inputs).

---

## 3. Screen Specifications & Flows

### 3.1. Native Splash Screen (`SplashScreen`)
- **Duration**: Minimum 1.5 seconds or until background initialization finishes.
- **Tasks during Splash**:
  1. Load and validate `tenant_config.json`.
  2. Retrieve the FCM token after the shared Firebase app has been explicitly initialized before `runApp` (see §5).
  3. Load saved session / cached academy if in Public mode.
  4. Perform connectivity check.
- **UI Elements**:
  - Tenant Logo centered (loaded dynamically from tenant assets).
  - Persian App Title (e.g. "سامانه جامع زبان‌آموزان").
  - Subtle loading indicator (`CircularProgressIndicator` with primary color).
  - Version label at the bottom (`v3.0.0`).

### 3.2. Academy Discovery Screen (`AcademyDiscoveryScreen` - Public Mode Only)
Provides two user journeys:

#### Tab/Option A: Search by National Code (ورود با کدملی)
- Input field: Clean 10-digit National Code (کد ملی) with Iranian national code validation rule.
- Action: "ورود" button.
- Logic:
  - Calls National Code Lookup API.
  - If single academy returned: Automatically select and proceed.
  - If multiple academies returned: Show bottom sheet / card list with academy names, branch codes, and logos for user selection.
  - Saves the selection in secure local storage.

#### Tab/Option B: QR Code Scanner (اسکن کیوآر کد آموزشگاه)
- Camera view integrated via `mobile_scanner`.
- Supports scanning academy registration desk QR codes.
- Logic:
  - Extracts the Academy Base URL or Tenant Identity.
  - Validates the scanned domain.
  - Saves as selected academy and immediately navigates to WebView.

### 3.3. Hybrid WebView Container (`WebViewScreen`)
- Uses `flutter_inappwebview`.
- Implements:
  - **Pull-to-refresh**.
  - **Hardware Back Button Handling**: Close an open portal dialog, then history back (`webViewController.canGoBack()`), before app exit.
  - **JS Bridge (`FlutterBridge`)**:
    - Sync Auth Tokens & Cookies (`token.webp` session handling).
    - Handle native file upload / camera permissions seamlessly.
    - Provide JavaScript call to switch academy in Public mode (`FlutterBridge.postMessage('switch_academy')`).
  - **Offline Overlay Screen**: When network drops, show graceful Persian offline screen with a "تلاش مجدد" (Retry) button.

---

## 4. Configuration Schema (`assets/config/tenant_config.json`)
```json
{
  "tenant_id": "ir.nscom.afaqdemo.student",
  "app_mode": "dedicated", 
  "app_name": "لیمس(دمو)",
  "branding": {
    "logo_asset_key": "ic_launcher_foreground"
  },
  "dedicated_config": {
    "academy_code": "1327"
  },
  "public_config": null
}
```

The portal address of a dedicated app is not in the config (decision 2026-12-26: academies change their
domain). The app gets it from studentpanel by academy code; see `CLAUDE.md`.

## 5. Shared Firebase Initialization and Build Contract

Tenant configs and `tenants/tenant_config.schema.json` are unchanged by Firebase
configuration. No Firebase values are staged into assets or tenant configs.

- One shared Android Firebase SDK app serves every tenant package. A new app only
  changes Android `applicationId` with respect to Firebase, through the builder's
  `android/tenant.properties`; it does not require another Console app/package
  registration. Repository tenant registration, config, icons, branding and
  signing remain required.
- Copy tracked `firebase.example.json` to gitignored root `firebase.local.json`.
  Exactly five nonblank string values become compile-time defines:
  `FIREBASE_API_KEY` (API key), `FIREBASE_APP_ID` (SDK app ID),
  `FIREBASE_MESSAGING_SENDER_ID` (sender/project number), `FIREBASE_PROJECT_ID`
  (project ID), and `FIREBASE_STORAGE_BUCKET` (bucket name).
  `FIREBASE_APP_ID` has the Android SDK form `1:<sender-id>:android:<hex-id>`;
  it is **not** the Android package name/applicationId.
- Builder `--firebase-config PATH` overrides the root default. Stage/build/run
  require valid options and reject placeholders; `--validate-only` does not read
  Firebase options. Both build and run pass
  `--dart-define-from-file=<absolute-config-path>` without logging actual values.
- A central Dart helper constructs explicit `FirebaseOptions` from these defines
  and initializes Firebase before `runApp`. The FCM background handler calls that
  same helper in its own isolate, reusing the options rather than relying on
  initialization state from the main isolate.
- CI stores the JSON object in repository secret `FIREBASE_OPTIONS_JSON`, writes
  the ignored local file without printing it, builds and removes it afterwards.
  Tenant validation remains independent. See `build_system/README.md` and
  `.github/CICD.md` for commands and setup.
- Verify API-key Android restrictions for every shipping package/signing
  certificate. Validate token acquisition/refresh, delivery and notification taps
  on real Android devices with functioning Google Play services (GMS). Structural
  validation does not prove shared-app compatibility on devices.
- Embedded defines are extractable from an APK, **not true credential secrecy**.
  Never embed server credentials; enforce backend authorization and Firebase rules.
