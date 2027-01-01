# CI/CD (GitHub Actions)

Workflow: [`.github/workflows/build.yml`](workflows/build.yml), on `ubuntu-latest`.

| Trigger | Tenants | Artifacts | Mode |
|---|---|---|---|
| push to `main` | variable `CI_DEFAULT_TENANTS`, else `ir.nscom.afaqdemo.student` | APK | release (debug if keystore secret missing) |
| push tag `v*` (e.g. `v3.0.1`) | `all` | APK + AAB | release (fails without signing) |
| Actions -> Build Android -> Run workflow | input `tenants` (default `ir.nscom.afaqdemo.student`) | input | input |

## Choosing tenants (and therefore dedicated vs public)

The mode is part of each tenant's `tenants/<id>/tenant_config.json`, so picking the
tenant picks the mode:

| Tenant | Mode | App opens |
|---|---|---|
| `ir.nscom.afaqdemo.student` | dedicated | `my.afaqdemo.nscom.ir` directly |
| `ir.nscom.lims.student` | public | academy discovery (national code / QR) |

**Manual run:** Actions -> Build Android -> Run workflow -> `tenants`:
`ir.nscom.afaqdemo.student` (one), `ir.nscom.afaqdemo.student,ir.nscom.lims.student`
(several; commas or spaces) or `all`. Unknown ids fail in the "Validate tenants" step.

**Push builds:** set the repository **variable** `CI_DEFAULT_TENANTS` (Settings ->
Secrets and variables -> Actions -> Variables) to the same format. No YAML edit needed.
Unset, pushes build `ir.nscom.afaqdemo.student`.

Each built APK is sent to Telegram with its tenant id, app name and mode in the caption.

APKs are split per ABI by default (`<id>-<version>-arm64-v8a.apk` ~24 MB,
`-armeabi-v7a.apk` ~20 MB) instead of one ~69 MB universal APK. Choose
`apk_layout: universal` in a manual run if you need a single file. Release builds are
Dart-obfuscated; keep the `symbols-*` artifact to decode crash stack traces
(`flutter symbolize -i trace.txt -d app.android-arm64.symbols`).

Version name: tag without `v` > `version_name` input > `pubspec.yaml`.
Version code: `github.run_number + vars.VERSION_CODE_OFFSET` (repository variable,
default 0). Set the offset above the highest versionCode already on the store.
The same number is passed as `APP_BUILD_NUMBER` (the base build the app sends to the version check;
per-ABI APKs add 1000/2000 to their versionCode, the define does not).

Outputs: run artifact `android-<version>-<environment>-<mode>-run<N>` (APKs, AABs, build reports),
a job summary table, and, if configured, a Telegram message plus every APK.

## Secrets (Settings -> Secrets and variables -> Actions -> New repository secret)

| Secret | Value |
|---|---|
| `FIREBASE_OPTIONS_JSON` | JSON object containing the five shared Firebase compile-time options (see below); required for every build, including debug |
| `KEYSTORE_BASE64` | base64 of the release `.jks` / `.keystore` file |
| `KEYSTORE_PASSWORD` | keystore (store) password |
| `KEY_ALIAS` | key alias inside the keystore |
| `KEY_PASSWORD` | key password (often the same as the store password) |
| `TELEGRAM_BOT_TOKEN` | token from @BotFather, e.g. `123456:ABC...` |
| `TELEGRAM_CHAT_ID` | chat id; channels look like `-100xxxxxxxxxx` |

Repository **variables** (Variables tab):

| Variable | Value |
|---|---|
| `VERSION_CODE_OFFSET` | Optional, default 0 |

### Environments (Settings -> Environments)

`API_BASE_URL` is a **variable of the environments `stage` and `production`**, not a repository variable: the public
studentpanel root, https, without `/api/v1`. Not a secret. **Required for dedicated tenants** (the app gets its portal
address from it; the build fails when empty). Public tenants without it never check for updates.

| Environment | `API_BASE_URL` | Used by |
|---|---|---|
| `stage` | `https://api.novin-stage.com/student` | pushes to `main`, manual runs by default |
| `production` | `https://api.novin-system.com/student` | tags `v*`, manual runs with `environment: production` |

The gateway serves studentpanel under `/student`; without it every call returns 404. The address is built into the app:
**never publish a `stage` build.** The environment is in the artifact name and in the Telegram caption.

### Shared Firebase options

Create `FIREBASE_OPTIONS_JSON` from the same JSON object used locally in root
`firebase.local.json` (copy the tracked `firebase.example.json` template and replace
its placeholders first). It contains exactly five nonblank string values:

- `FIREBASE_API_KEY`: Firebase API key.
- `FIREBASE_APP_ID`: Android Firebase **SDK app ID**, in
  `1:<sender-id>:android:<hex-id>` form, **not** an Android package/applicationId.
- `FIREBASE_MESSAGING_SENDER_ID`: messaging sender/project number.
- `FIREBASE_PROJECT_ID`: Firebase project ID.
- `FIREBASE_STORAGE_BUCKET`: Storage bucket name.

The workflow validates tenants and runs standard-library build-tool tests before
accessing this secret. Tenant validation works without Firebase configuration.
Only the options-writing step receives the secret through its environment; it
writes the ignored root `firebase.local.json` with restrictive permissions without
printing its contents. The builder validates it and passes its absolute path with
`--dart-define-from-file` to Flutter. Missing/invalid options fail builds clearly;
debug fallback for a missing keystore does not bypass this requirement. The file
is removed in the always-run cleanup step and is never uploaded with artifacts.
For local overrides use builder `--firebase-config PATH`.

Dart initializes Firebase explicitly through one helper before `runApp`; the FCM
background isolate uses the same options/helper independently. All tenant APKs
share one Firebase app. Adding a tenant changes Android `applicationId` through
`android/tenant.properties` with respect to Firebase, not Console registrations;
repository tenant config, icons, branding and signing setup remain required.

Validate API-key Android package/signing-certificate restrictions and test FCM on
real devices with Google Play services for each shipping identity. Sharing options
is not proof that Firebase accepts every package. Defines are embedded in the APK
and extractable, **not true credential secrecy**; do not embed server credentials.
See [`build_system/README.md`](../build_system/README.md) for the full contract.

### Keystore -> base64

PowerShell (Windows). Do **not** use `certutil -encode`, it adds header lines:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\path\release.jks")) | Set-Clipboard
```

macOS / Linux:

```bash
base64 -w0 release.jks   # Linux
base64 -i release.jks    # macOS
```

Paste the clipboard into `KEYSTORE_BASE64`. Check alias and passwords locally first:

```bash
keytool -list -v -keystore release.jks   # prompts for the store password, prints aliases
```

The workflow decodes the keystore into `$RUNNER_TEMP` (outside the repo), verifies it with
`keytool`, exposes it to Gradle as `SIGNING_NSCOM_*` **only in the Build step**, and
deletes it afterwards. GitHub masks secret values in logs. Keystores never go into git
(`*.jks`, `*.keystore`, `cicd.rar` are gitignored).

If a tenant uses a different `android.signingProfile` (e.g. `acme`), add
`SIGNING_ACME_*` env lines to the Build step, with their own secrets.

### Telegram

1. Create a bot with @BotFather and copy the token.
2. Add the bot to the channel/group as an **admin** (channels) or member (groups).
3. Get the chat id: post a message in the chat, then open
   `https://api.telegram.org/bot<TOKEN>/getUpdates` and read `chat.id`
   (for channels, forward a channel post to @userinfobot, or check getUpdates).
4. Bot API uploads are limited to 50 MB. Larger APKs get a link to the run instead.

Telegram failures do not fail the build (`continue-on-error`). They show as an error
annotation on the run.

## iOS (`build-ios.yml`)

Runs on a macOS runner: one tenant, a debug app on a simulator with pictures, WebView checks (`tools/ios_ci/`), the Swift tests and an
unsigned release build. It needs no secret; `API_BASE_URL` comes from the chosen environment. Until the file is in the default branch it
only starts with a push to `feat/ios-support`. Results are in the artifact `ios-<environment>-run<N>`. Status: `docs/PLAN_IOS.md`.

## Network note

Locally, Gradle goes through `maven.myket.ir` because dl.google.com is blocked.
GitHub runners skip that mirror (`GITHUB_ACTIONS=true` in `android/settings.gradle.kts`,
and `GRADLE_MAVEN_MIRRORS` in the workflow points at the official repositories).
