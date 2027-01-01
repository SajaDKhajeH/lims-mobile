"""Build-tool regression tests. All options and project files are synthetic."""

import contextlib
import io
import json
import os
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile
from unittest import mock
import zlib

from build_system import build_tenant as builder, ios_icon


API = ("--api-base-url", "https://api.unit.invalid")


class ProjectTestCase(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.tenant_id = "org.unit.unregistered"
        self.tenant_dir = self.root / "tenants" / self.tenant_id
        self.tenant_dir.mkdir(parents=True)
        self.config = {
            "tenantId": self.tenant_id,
            "applicationId": self.tenant_id,
            "appName": "Unit tenant",
            "appType": "student",
            "appMode": "dedicated",
            "academyCode": "123",
        }
        (self.tenant_dir / "tenant_config.json").write_text(json.dumps(self.config), encoding="utf-8")
        for density in builder.ICON_DENSITIES:
            icon = self.tenant_dir / "icons" / f"mipmap-{density}" / builder.ICON_FILENAME
            icon.parent.mkdir(parents=True)
            icon.write_bytes(b"unit-icon")
        # A broken historical pool must not be indexed, even if still present.
        pool = self.root / "tenants" / "_shared" / "firebase"
        pool.mkdir(parents=True)
        (pool / "broken.json").write_text("not JSON", encoding="utf-8")
        self.firebase_path = self.root / "firebase.local.json"
        self.options = {
            "FIREBASE_API_KEY": "unit-api-key-not-a-real-key",
            "FIREBASE_APP_ID": "1:1234567890:android:abc123de",
            "FIREBASE_MESSAGING_SENDER_ID": "1234567890",
            "FIREBASE_PROJECT_ID": "unit-project",
            "FIREBASE_STORAGE_BUCKET": "unit-project.firebasestorage.app",
        }
        paths = {
            "ROOT": self.root,
            "TENANTS_DIR": self.root / "tenants",
            "OUT_DIR": self.root / "out",
            "DEFAULT_FIREBASE_CONFIG": self.firebase_path,
            "DEFAULT_IOS_FIREBASE_CONFIG": self.root / "firebase.ios.local.json",
            "STAGED_IOS_XCCONFIG": self.root / "ios" / "Flutter" / "Tenant.xcconfig",
            "STAGED_IOS_ICON_DIR": self.root / "ios" / "TenantIcon.appiconset",
            "ICON_LIBRARY_DIR": self.root / "library",
            "STAGED_TENANT_CONFIG": self.root / "assets" / "tenant" / "tenant_config.json",
            "STAGED_BRANDING_DIR": self.root / "assets" / "branding",
            "STAGED_TENANT_PROPERTIES": self.root / "android" / "tenant.properties",
            "STAGED_RES_DIR": self.root / "android" / "app" / "tenant_generated" / "res",
            "MIRROR_INIT_SCRIPT": self.root / "mirror.init.gradle.kts",
            "PRIVATE_GRADLE_HOME": self.root / "private-gradle",
            "SHARED_GRADLE_CACHE": self.root / "shared-cache",
        }
        patcher = mock.patch.multiple(builder, **paths)
        patcher.start()
        self.addCleanup(patcher.stop)
        builder.STAGED_TENANT_CONFIG.parent.mkdir(parents=True)
        builder.STAGED_TENANT_PROPERTIES.parent.mkdir(parents=True)
        builder.STAGED_IOS_XCCONFIG.parent.mkdir(parents=True)
        # Defaults must not come from the developer's or CI's environment.
        environment = mock.patch.dict(os.environ)
        environment.start()
        self.addCleanup(environment.stop)
        for key in ("API_BASE_URL", "VERSION_NAME", "VERSION_CODE", "TARGET_TENANTS"):
            os.environ.pop(key, None)
        self.output = io.StringIO()
        redirect = contextlib.redirect_stdout(self.output)
        redirect.__enter__()
        self.addCleanup(redirect.__exit__, None, None, None)

    def write_options(self, options=None, path=None):
        target = path or self.firebase_path
        target.write_text(json.dumps(self.options if options is None else options), encoding="utf-8")
        return target

    def main_args(self, *extra):
        return ["--tenants", self.tenant_id, "--mode", "debug", *extra]

    def assert_no_option_values(self, text):
        for value in self.options.values():
            self.assertNotIn(value, text)


class FirebaseValidationTests(ProjectTestCase):
    def test_valid_android_options(self):
        builder.validate_firebase_config(self.write_options())

    def test_default_and_override_paths_are_absolute(self):
        self.assertEqual(builder.parse_args([]).firebase_config, self.firebase_path)
        relative = Path("unit-options.json")
        self.assertEqual(
            builder.parse_args(["--firebase-config", str(relative)]).firebase_config,
            relative.resolve(),
        )

    def test_missing_file(self):
        with self.assertRaisesRegex(builder.TenantError, "missing.*firebase.example.json"):
            builder.validate_firebase_config(self.firebase_path)

    def test_unreadable_file_has_sanitized_error(self):
        self.write_options()
        with mock.patch.object(Path, "read_text", side_effect=OSError(self.options["FIREBASE_API_KEY"])):
            with self.assertRaises(builder.TenantError) as error:
                builder.validate_firebase_config(self.firebase_path)
        self.assert_no_option_values(str(error.exception))

    def test_malformed_json_or_encoding_has_sanitized_error(self):
        for content in (b"\xff", ('{"' + self.options["FIREBASE_API_KEY"] + '": invalid}').encode()):
            with self.subTest(content=content):
                self.firebase_path.write_bytes(content)
                with self.assertRaisesRegex(builder.TenantError, "readable UTF-8 JSON") as error:
                    builder.validate_firebase_config(self.firebase_path)
                self.assert_no_option_values(str(error.exception))

    def test_json_root_must_be_object(self):
        for value in ([], "unit", None, 123):
            with self.subTest(value=value):
                self.firebase_path.write_text(json.dumps(value), encoding="utf-8")
                with self.assertRaisesRegex(builder.TenantError, "JSON object"):
                    builder.validate_firebase_config(self.firebase_path)

    def test_exactly_five_required_keys(self):
        for key in builder.FIREBASE_FIELDS:
            with self.subTest(missing=key):
                options = dict(self.options)
                del options[key]
                with self.assertRaisesRegex(builder.TenantError, "exactly these five keys"):
                    builder.validate_firebase_config(self.write_options(options))
        options = {**self.options, "UNEXPECTED_SERVER_SECRET": "must-not-leak"}
        with self.assertRaises(builder.TenantError) as error:
            builder.validate_firebase_config(self.write_options(options))
        self.assertNotIn("must-not-leak", str(error.exception))
        self.assertNotIn("UNEXPECTED_SERVER_SECRET", str(error.exception))

    def test_each_option_requires_nonblank_string(self):
        for key in builder.FIREBASE_FIELDS:
            for value in (None, 123, True, [], {}, "", " \t\n"):
                with self.subTest(key=key, value=value):
                    options = {**self.options, key: value}
                    with self.assertRaisesRegex(builder.TenantError, key + ".*nonblank string"):
                        builder.validate_firebase_config(self.write_options(options))

    def test_placeholders_and_surrounding_whitespace_are_rejected(self):
        for key in builder.FIREBASE_FIELDS:
            for value in ("REPLACE_ME", "your-api-key", "TODO", "<value>", "placeholder-value", "CHANGEME", "xxx", "example-project", " valid "):
                with self.subTest(key=key, value=value):
                    options = {**self.options, key: value}
                    with self.assertRaisesRegex(builder.TenantError, key + ".*placeholder") as error:
                        builder.validate_firebase_config(self.write_options(options))
                    self.assertNotIn(value, str(error.exception))

    def test_app_id_must_be_android_sdk_id_not_package(self):
        for value in (self.tenant_id, "1:123:ios:abc123", "1:123:web:abc123", "1:abc:android:123", "1:123:android:", "1:123:android:not-hex"):
            with self.subTest(value=value):
                options = {**self.options, "FIREBASE_APP_ID": value}
                with self.assertRaisesRegex(builder.TenantError, "Android Firebase SDK app ID") as error:
                    builder.validate_firebase_config(self.write_options(options))
                self.assertNotIn(value, str(error.exception))


class TenantPipelineTests(ProjectTestCase):
    def test_validation_needs_no_firebase_or_registration(self):
        tenant = builder.load_tenant(self.tenant_id)
        self.assertEqual(builder.validate_tenant(tenant, require_signing=False), [])
        with mock.patch.object(builder, "validate_firebase_config", side_effect=AssertionError("must not read options")):
            self.assertEqual(builder.main(self.main_args("--validate-only")), 0)
        self.assertFalse(self.firebase_path.exists())
        self.assertFalse(builder.STAGED_TENANT_CONFIG.exists())

    def test_validate_only_ignores_invalid_explicit_options(self):
        self.firebase_path.write_text("not JSON", encoding="utf-8")
        self.assertEqual(builder.main(self.main_args("--validate-only", "--firebase-config", str(self.firebase_path))), 0)

    def test_stage_build_and_run_fail_before_staging_without_options(self):
        for action in (["--stage-only"], ["--run"], ["--artifact", "apk"]):
            with self.subTest(action=action), mock.patch.object(builder, "stage_tenant") as stage, mock.patch.object(builder, "run_flutter") as flutter:
                with self.assertRaisesRegex(SystemExit, "Firebase options file is missing"):
                    builder.main(self.main_args(*action))
                stage.assert_not_called()
                flutter.assert_not_called()

    def test_stage_build_and_run_fail_before_staging_with_invalid_options(self):
        options = {**self.options, "FIREBASE_APP_ID": self.tenant_id}
        self.write_options(options)
        for action in (["--stage-only"], ["--run"], ["--artifact", "apk"]):
            with self.subTest(action=action), mock.patch.object(builder, "stage_tenant") as stage:
                with self.assertRaisesRegex(SystemExit, "Android Firebase SDK app ID"):
                    builder.main(self.main_args(*action))
                stage.assert_not_called()

    def test_staging_preserves_tenant_properties_icons_and_logo_without_firebase_assets(self):
        self.write_options()
        self.assertEqual(builder.main(self.main_args("--stage-only")), 0)
        self.assertEqual(json.loads(builder.STAGED_TENANT_CONFIG.read_text(encoding="utf-8")), self.config)
        properties = builder.STAGED_TENANT_PROPERTIES.read_text(encoding="utf-8")
        self.assertIn(f"applicationId={self.tenant_id}", properties)
        self.assertIn("signingProfile=nscom", properties)
        for density in builder.ICON_DENSITIES:
            self.assertEqual((builder.STAGED_RES_DIR / f"mipmap-{density}" / builder.ICON_FILENAME).read_bytes(), b"unit-icon")
        self.assertEqual((builder.STAGED_BRANDING_DIR / "logo.png").read_bytes(), b"unit-icon")
        self.assertEqual(
            {p.relative_to(self.root / "assets").as_posix() for p in (self.root / "assets").rglob("*") if p.is_file()},
            {"tenant/tenant_config.json", "branding/.gitkeep", "branding/logo.png"},
        )
        self.assert_no_option_values(self.output.getvalue() + properties)

    def test_build_commands_pass_absolute_shared_options_and_collect_artifacts(self):
        override = self.root / "shared options.json"
        self.write_options(path=override)
        # run_flutter normally creates the log/artifact directory; it is mocked here.
        (builder.OUT_DIR / self.tenant_id).mkdir(parents=True)
        for kind in ("apk", "appbundle"):
            with self.subTest(kind=kind):
                produced = (self.root / "build" / "app" / "outputs" / "flutter-apk" / "app-debug.apk"
                            if kind == "apk" else self.root / "build" / "app" / "outputs" / "bundle" / "debug" / "app-debug.aab")
                produced.parent.mkdir(parents=True, exist_ok=True)
                produced.write_bytes(b"unit-artifact")
                with mock.patch.object(builder, "run_flutter", return_value=0) as flutter:
                    self.assertEqual(builder.main(self.main_args(
                        "--artifact", kind, "--firebase-config", str(override), *API)), 0)
                command = flutter.call_args.args[0]
                self.assertEqual(command[:3], ["build", kind, "--debug"])
                self.assertIn(f"--dart-define-from-file={override}", command)
                self.assertIn("--dart-define=APP_VERSION=3.0.0", command)
                self.assertIn("--dart-define=APP_BUILD_NUMBER=1", command)
                self.assertIn("--dart-define=API_BASE_URL=https://api.unit.invalid", command)
                self.assert_no_option_values(" ".join(command))
                final = builder.OUT_DIR / self.tenant_id / f"{self.tenant_id}-3.0.0-debug{produced.suffix}"
                self.assertEqual(final.read_bytes(), b"unit-artifact")
        self.assert_no_option_values(self.output.getvalue())
        self.assert_no_option_values((builder.OUT_DIR / "build_report.json").read_text(encoding="utf-8"))

    def test_run_command_passes_default_and_override_shared_options(self):
        override = self.root / "run options.json"
        for path, arguments in ((self.firebase_path, []), (override, ["--firebase-config", str(override)])):
            with self.subTest(path=path):
                self.write_options(path=path)
                with mock.patch.object(builder, "run_flutter", return_value=0) as flutter:
                    self.assertEqual(builder.main(self.main_args("--run", *API, *arguments)), 0)
                command = flutter.call_args.args[0]
                self.assertEqual(command[:2], ["run", "--debug"])
                self.assertIn(f"--dart-define-from-file={path}", command)
                self.assertIn("--dart-define=APP_VERSION=3.0.0", command)
                self.assertIn("--dart-define=APP_BUILD_NUMBER=1", command)
                self.assert_no_option_values(" ".join(command) + self.output.getvalue())

    def test_release_signing_validation_is_preserved(self):
        tenant = builder.load_tenant(self.tenant_id)
        with mock.patch.dict(os.environ, {}, clear=True):
            self.assertTrue(any("missing signing env vars" in error for error in builder.validate_tenant(tenant, require_signing=True)))
            store = self.root / "release.jks"
            store.write_bytes(b"unit-keystore")
            signing = {f"SIGNING_NSCOM_{key}": "unit-signing" for key in builder.SIGNING_FIELDS}
            signing["SIGNING_NSCOM_STORE_FILE"] = str(store)
            with mock.patch.dict(os.environ, signing):
                self.assertEqual(builder.validate_tenant(tenant, require_signing=True), [])

    def test_gradle_home_and_log_contain_paths_not_options(self):
        self.write_options()
        builder.MIRROR_INIT_SCRIPT.write_text("// unit mirror", encoding="utf-8")
        (builder.SHARED_GRADLE_CACHE / "modules-2").mkdir(parents=True)
        log = builder.OUT_DIR / "build.log"
        with mock.patch.dict(os.environ, {}, clear=True), mock.patch.object(builder, "flutter_executable", return_value="flutter"), mock.patch.object(builder.subprocess, "run") as subprocess_run:
            subprocess_run.return_value.returncode = 0
            self.assertEqual(builder.run_flutter(["build", "apk", f"--dart-define-from-file={self.firebase_path}"], log_path=log), 0)
        environment = subprocess_run.call_args.kwargs["env"]
        self.assertEqual(environment["GRADLE_USER_HOME"], str(builder.PRIVATE_GRADLE_HOME))
        self.assertEqual(environment["GRADLE_RO_DEP_CACHE"], str(builder.SHARED_GRADLE_CACHE))
        self.assertTrue((builder.PRIVATE_GRADLE_HOME / "init.d" / builder.MIRROR_INIT_SCRIPT.name).is_file())
        self.assertIn(str(self.firebase_path), log.read_text(encoding="utf-8"))
        self.assert_no_option_values(log.read_text(encoding="utf-8"))



class VersionCheckDefineTests(ProjectTestCase):
    """APP_BUILD_NUMBER and API_BASE_URL (PLAN_VERSION_CHECK.md §2.5, §2.6)."""

    def flutter_command(self, *extra):
        self.write_options()
        if "API_BASE_URL" not in os.environ:
            extra = (*API, *extra)
        with mock.patch.object(builder, "run_flutter", return_value=0) as flutter:
            self.assertEqual(builder.main(self.main_args("--run", *extra)), 0)
        return flutter.call_args.args[0]

    def test_default_version_is_3_0_0(self):
        args = builder.parse_args(["--tenants", self.tenant_id])
        self.assertEqual(args.version_name, "3.0.0")
        self.assertEqual(args.api_base_url, "")

    def test_build_number_is_the_base_version_code(self):
        self.write_options()
        (builder.OUT_DIR / self.tenant_id).mkdir(parents=True)
        apk_dir = self.root / "build" / "app" / "outputs" / "flutter-apk"
        apk_dir.mkdir(parents=True)
        for abi in ("armeabi-v7a", "arm64-v8a"):
            (apk_dir / f"app-{abi}-debug.apk").write_bytes(b"unit-artifact")
        with mock.patch.object(builder, "run_flutter", return_value=0) as flutter:
            self.assertEqual(builder.main(self.main_args(
                "--artifact", "apk", "--split-per-abi", "--target-platforms", "android-arm,android-arm64",
                "--version-code", "302", "--api-base-url", "https://api.unit.invalid/studentpanel/")), 0)
        command = flutter.call_args.args[0]
        # Split APKs get versionCode 1302/2302; the app still compares 302.
        self.assertIn("--build-number=302", command)
        self.assertIn("--dart-define=APP_BUILD_NUMBER=302", command)
        self.assertIn("--dart-define=API_BASE_URL=https://api.unit.invalid/studentpanel", command)

    def test_run_gets_the_same_defines_from_the_environment(self):
        with mock.patch.dict(os.environ, {"API_BASE_URL": "https://api.unit.invalid", "VERSION_CODE": "7"}):
            command = self.flutter_command()
        self.assertIn("--dart-define=APP_BUILD_NUMBER=7", command)
        self.assertIn("--dart-define=API_BASE_URL=https://api.unit.invalid", command)

    def test_invalid_api_base_url_is_rejected(self):
        for value in ("http://api.unit.invalid", "api.unit.invalid", "https://", "https://api.unit.invalid/?a=1",
                      "https://api.unit.invalid/#x", "https://api unit.invalid"):
            with self.subTest(value=value), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit):
                    builder.parse_args(["--tenants", self.tenant_id, "--api-base-url", value])

    def test_version_code_must_be_positive(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            builder.parse_args(["--tenants", self.tenant_id, "--version-code", "0"])

    def test_release_build_without_api_base_url_warns(self):
        self.write_options()
        with mock.patch.object(builder, "validate_tenant", return_value=["stop before building"]):
            builder.main(["--tenants", self.tenant_id, "--mode", "release"])
        self.assertIn("API_BASE_URL is empty", self.output.getvalue())

    def test_debug_and_validate_do_not_warn(self):
        self.assertEqual(builder.main(self.main_args("--validate-only")), 0)
        self.flutter_command()
        self.assertNotIn("API_BASE_URL is empty", self.output.getvalue())


class PortalAddressTests(ProjectTestCase):
    """Dedicated apps ask the server for their portal address; it is never in the config."""

    def write_config(self, **changes):
        config = {k: v for k, v in {**self.config, **changes}.items() if v is not None}
        (self.tenant_dir / "tenant_config.json").write_text(json.dumps(config), encoding="utf-8")

    def errors(self, **changes):
        self.write_config(**changes)
        return builder.validate_tenant(builder.load_tenant(self.tenant_id), require_signing=False)

    def test_config_has_no_portal_address(self):
        self.assertEqual(self.errors(), [])
        self.assertEqual(self.errors(web={"allowedHosts": []}), [])
        self.assertTrue(any("web.baseUrl" in e for e in self.errors(web={"baseUrl": "https://unit.invalid"})))

    def test_academy_code_must_be_a_customer_id(self):
        for value in ("abc", "0", "12 3", "TODO"):
            with self.subTest(value=value):
                self.assertTrue(any("academyCode" in e for e in self.errors(academyCode=value)))

    def test_dedicated_build_and_run_need_the_api(self):
        self.write_options()
        for extra in (("--artifact", "apk"), ("--run",)):
            with self.subTest(extra=extra), mock.patch.object(builder, "run_flutter", return_value=0) as flutter:
                self.assertEqual(builder.main(self.main_args(*extra)), 1)
                flutter.assert_not_called()
        self.assertIn("a dedicated app could not find its portal", self.output.getvalue())
        # DEV_PORTAL_URL runs stage first and then call flutter directly (Deploy-Local.md).
        self.assertEqual(builder.main(self.main_args("--stage-only")), 0)
        self.assertEqual(builder.main(self.main_args("--validate-only")), 0)

    def test_public_run_works_without_the_api(self):
        self.write_options()
        self.write_config(appMode="public", academyCode=None, public={"allowedDomains": ["unit.invalid"]})
        with mock.patch.object(builder, "run_flutter", return_value=0):
            self.assertEqual(builder.main(self.main_args("--run")), 0)


BUNDLE_ID = "org.unit.unregistered.ios"


def png(size, colour=2, pixel=b"\x10\x20\x30", extra=(), filters=None, interlace=0):
    """A one-colour PNG; `pixel` holds the bytes of one pixel."""
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    raw = b"".join(bytes([filters or 0]) + pixel * size for _ in range(size))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, colour, 0, 0, interlace))
            + b"".join(chunk(k, b) for k, b in extra) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class IosIconTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.source = Path(temporary.name) / "source.png"
        self.target = Path(temporary.name) / "target.png"

    def convert(self, content):
        self.source.write_bytes(content)
        ios_icon.make_ios_icon(self.source, self.target)
        return ios_icon.read_opaque(self.target)

    def test_every_colour_type_becomes_an_opaque_1024_icon(self):
        cases = {
            "rgb": (png(4), b"\x10\x20\x30"),
            "transparent rgba is white": (png(4, 6, b"\x10\x20\x30\x00"), b"\xff\xff\xff"),
            "opaque rgba": (png(4, 6, b"\x10\x20\x30\xff"), b"\x10\x20\x30"),
            "grey": (png(4, 0, b"\x40"), b"\x40\x40\x40"),
            "half transparent grey": (png(4, 4, b"\x00\x80"), b"\x7f\x7f\x7f"),
            "palette": (png(4, 3, b"\x01", [(b"PLTE", b"\x00\x00\x00\x10\x20\x30")]), b"\x10\x20\x30"),
            "transparent palette": (
                png(4, 3, b"\x00", [(b"PLTE", b"\x10\x20\x30"), (b"tRNS", b"\x00")]), b"\xff\xff\xff"),
        }
        for name, (content, expected) in cases.items():
            with self.subTest(name):
                width, height, rows = self.convert(content)
                self.assertEqual((width, height), (1024, 1024))
                self.assertEqual({row[i:i + 3] for row in rows[::200] for i in range(0, len(row), 300)}, {expected})
                self.assertEqual(self.target.read_bytes()[25], 2, "colour type without alpha")

    def test_every_filter_is_decoded(self):
        # Filter 1 adds the pixel to the left, 2 the one above, 3 their mean, 4 the Paeth guess.
        expected = {1: (1, 2, 3), 2: (1, 1, 1), 3: (1, 1, 1), 4: (1, 2, 3)}
        for kind, first_row in expected.items():
            with self.subTest(filter=kind):
                self.source.write_bytes(png(3, 0, b"\x01", filters=kind))
                rows = ios_icon.read_opaque(self.source)[2]
                self.assertEqual(tuple(rows[0][::3]), first_row)
        self.source.write_bytes(png(3, 0, b"\x01", filters=2))
        self.assertEqual([row[0] for row in ios_icon.read_opaque(self.source)[2]], [1, 2, 3])

    def test_unusable_icons_are_refused(self):
        for content in (b"unit-icon", png(4, interlace=1), png(4)[:50]):
            with self.subTest(content=content[:12]):
                with self.assertRaises(ios_icon.IconError):
                    self.convert(content)

    def test_real_icons_of_the_repository(self):
        icons = Path(__file__).resolve().parents[2] / "tenants" / "ir.nscom.lims.student" / "icons"
        width, height, rows = ios_icon.read_opaque(icons / "ir.nscom.afaqdemo.student.png")
        self.assertEqual((width, height, len(rows), len(rows[0])), (512, 512, 512, 512 * 3))


class IosBuildTests(ProjectTestCase):
    def setUp(self):
        super().setUp()
        self.write_config(ios={"bundleId": BUNDLE_ID})
        builder.ICON_LIBRARY_DIR.mkdir()
        (builder.ICON_LIBRARY_DIR / f"{self.tenant_id}.png").write_bytes(png(512))
        (self.tenant_dir / "icons" / "mipmap-xxxhdpi" / builder.ICON_FILENAME).write_bytes(png(192))

    def write_config(self, **changes):
        config = {k: v for k, v in {**self.config, **changes}.items() if v is not None}
        (self.tenant_dir / "tenant_config.json").write_text(json.dumps(config), encoding="utf-8")

    def ios_options(self):
        return {**self.options, "FIREBASE_APP_ID": "1:1234567890:ios:abc123de"}

    def fake_flutter(self, folder):
        def run(command, **_):
            app = self.root / "build" / "ios" / folder / "Runner.app"
            app.mkdir(parents=True, exist_ok=True)
            (app / "Runner").write_bytes(b"app")
            self.command = command
            return mock.Mock(returncode=0)

        return mock.patch.multiple(
            builder, flutter_executable=lambda: "flutter", gradle_environment=lambda: {"GRADLE_USER_HOME": ""},
            subprocess=mock.Mock(run=run))

    def test_simulator_build_without_firebase(self):
        with self.fake_flutter("iphonesimulator"):
            self.assertEqual(builder.main(self.main_args("--artifact", "ios-simulator", *API)), 0)
        self.assertEqual(self.command[1:5], ["build", "ios", "--debug", "--simulator"])
        self.assertIn(f"--dart-define=API_BASE_URL={API[1]}", self.command)
        self.assertFalse([a for a in self.command if a.startswith("--dart-define-from-file")])
        self.assertIn("no notifications", self.output.getvalue())
        self.assertTrue((self.root / "out" / BUNDLE_ID / f"{BUNDLE_ID}-3.0.0-ios-simulator.app" / "Runner").is_file())

    def test_unsigned_release_needs_no_android_keystore(self):
        with self.fake_flutter("iphoneos"):
            self.assertEqual(
                builder.main(["--tenants", self.tenant_id, "--artifact", "ios-unsigned", *API]), 0)
        self.assertEqual(self.command[1:5], ["build", "ios", "--release", "--no-codesign"])
        ipa = self.root / "out" / BUNDLE_ID / f"{BUNDLE_ID}-3.0.0-ios-unsigned.ipa"
        with zipfile.ZipFile(ipa) as archive:
            self.assertEqual(archive.read("Payload/Runner.app/Runner"), b"app")

    def test_ios_firebase_options_are_passed_and_checked(self):
        path = self.write_options(self.ios_options(), builder.DEFAULT_IOS_FIREBASE_CONFIG)
        with self.fake_flutter("iphonesimulator"):
            self.assertEqual(builder.main(self.main_args("--artifact", "ios-simulator", *API)), 0)
        self.assertIn(f"--dart-define-from-file={path}", self.command)

        self.write_options(self.options, path)
        with self.assertRaisesRegex(SystemExit, "iOS Firebase SDK app ID"):
            builder.main(self.main_args("--artifact", "ios-simulator", *API))

    def test_staging_writes_the_ios_files_only(self):
        self.write_config(ios={"bundleId": BUNDLE_ID}, appName="لیمس(دمو)")
        self.assertEqual(builder.main(self.main_args("--stage-only", "--platform", "ios")), 0)
        text = builder.STAGED_IOS_XCCONFIG.read_text(encoding="utf-8")
        self.assertIn(f"TENANT_BUNDLE_ID = {BUNDLE_ID}\n", text)
        self.assertIn("TENANT_APP_NAME = لیمس(دمو)\n", text)
        self.assertEqual(ios_icon.png_size(builder.STAGED_IOS_ICON_DIR / builder.IOS_ICON_FILENAME), (1024, 1024))
        contents = json.loads((builder.STAGED_IOS_ICON_DIR / "Contents.json").read_text(encoding="utf-8"))
        self.assertEqual(contents["images"][0]["filename"], builder.IOS_ICON_FILENAME)
        self.assertFalse(builder.STAGED_TENANT_PROPERTIES.exists())
        self.assertFalse(builder.STAGED_RES_DIR.exists())

    def test_android_staging_does_not_touch_ios(self):
        self.write_options()
        self.assertEqual(builder.main(self.main_args("--stage-only")), 0)
        self.assertTrue(builder.STAGED_TENANT_PROPERTIES.exists())
        self.assertFalse(builder.STAGED_IOS_XCCONFIG.exists())

    def test_own_icon_comes_first_and_a_small_one_warns(self):
        own = self.tenant_dir / "icons" / "ios" / "icon.png"
        own.parent.mkdir()
        own.write_bytes(png(1024))
        tenant = builder.load_tenant(self.tenant_id)
        self.assertEqual(builder.ios_icon_source(tenant), own)
        own.unlink()
        (builder.ICON_LIBRARY_DIR / f"{self.tenant_id}.png").write_bytes(png(144))
        self.assertEqual(builder.ios_icon_source(tenant).parent.name, "mipmap-xxxhdpi")
        self.assertIn("will be blurred", self.output.getvalue())

    def test_large_icon_of_another_academy_is_not_used(self):
        tenant = builder.load_tenant(self.tenant_id)
        library = builder.ICON_LIBRARY_DIR / f"{self.tenant_id}.png"
        self.assertEqual(builder.ios_icon_source(tenant), library)
        library.write_bytes(png(512, pixel=b"\xf0\x20\x30"))
        self.assertEqual(builder.ios_icon_source(tenant).parent.name, "mipmap-xxxhdpi")
        self.assertIn("another picture", self.output.getvalue())

    def test_bundle_id_is_needed_for_ios_only(self):
        self.write_config()
        self.assertEqual(builder.main(self.main_args("--validate-only")), 0)
        self.assertEqual(builder.main(self.main_args("--validate-only", "--platform", "ios")), 1)
        self.assertIn("no iOS app yet", self.output.getvalue())

    def test_invalid_bundle_ids_are_refused_everywhere(self):
        for ios in ({}, {"bundleId": ""}, {"bundleId": "ir.unit.LIMS-Student"}, {"bundleId": "ir.unit_a.student"}, "x"):
            with self.subTest(ios=ios):
                self.write_config(ios=ios)
                self.assertEqual(builder.main(self.main_args("--validate-only")), 1)

    def test_name_that_breaks_the_xcconfig_is_refused(self):
        self.write_config(ios={"bundleId": BUNDLE_ID}, appName="Unit // tenant")
        self.assertEqual(builder.main(self.main_args("--stage-only", "--platform", "ios")), 1)

    def test_wrong_combinations_are_refused(self):
        with contextlib.redirect_stderr(io.StringIO()):
            for extra in (("--artifact", "ios-simulator", "--mode", "release"),
                          ("--artifact", "apk", "--platform", "ios"),
                          ("--artifact", "ios-unsigned", "--platform", "android")):
                with self.subTest(extra=extra), self.assertRaises(SystemExit):
                    builder.parse_args(list(extra))


if __name__ == "__main__":
    unittest.main()
