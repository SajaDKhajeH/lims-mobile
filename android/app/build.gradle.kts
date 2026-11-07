import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// Tenant injection
//
// build_system/build_tenant.py stages one tenant at a time by writing:
//   android/tenant.properties            applicationId, appName, signingProfile
//   android/app/google-services.json     single-client Firebase config
//   android/app/tenant_generated/res/    launcher icons (mipmap-*)
// All three are gitignored. Without them the app builds as the dev tenant.
// ---------------------------------------------------------------------------
val tenantProps = Properties().apply {
    val file = rootProject.file("tenant.properties")
    if (file.exists()) file.reader(Charsets.UTF_8).use { load(it) }
}
fun tenant(key: String, fallback: String): String = tenantProps.getProperty(key) ?: fallback

val tenantApplicationId = tenant("applicationId", "ir.nscom.student_shell")
val tenantAppName = tenant("appName", "Student Shell (dev)")
val tenantResDir = file("tenant_generated/res")

// Release signing: secrets only come from the environment (CI secrets),
// selected by the tenant's signing profile, e.g. SIGNING_NSCOM_STORE_FILE.
val signingProfile = tenant("signingProfile", "nscom").uppercase()
fun signingEnv(name: String): String? = System.getenv("SIGNING_${signingProfile}_$name")
val hasReleaseSigning = listOf("STORE_FILE", "STORE_PASSWORD", "KEY_ALIAS", "KEY_PASSWORD")
    .all { !signingEnv(it).isNullOrBlank() }

android {
    // namespace is the Kotlin/R package, independent of the per-tenant applicationId.
    namespace = "ir.nscom.student_shell"
    compileSdk = flutter.compileSdkVersion
    // Required even without native code: the Flutter Gradle plugin forces an
    // NDK-backed CMake config on every app (FlutterPluginUtils.forceNdkDownload).
    // The NDK must be pre-installed; dl.google.com/android/repository is blocked
    // on our network, so AGP cannot auto-download it. Plugins with real native
    // code (e.g. jni via path_provider_android) also pin flutter.ndkVersion, so
    // exactly 28.2.13676358 must be installed under <sdk>/ndk/.
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = tenantApplicationId
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Supplied by `flutter build --build-number/--build-name`.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = tenantAppName
        // Payment deep link host: lims://<applicationId>/payment. Lowercase because
        // Android matches custom-scheme hosts case-sensitively while browsers
        // lowercase them (some legacy ids start with "Ir."). Must match
        // paymentCallbackUri() in lib/core/payment/payment_deep_link.dart.
        manifestPlaceholders["deepLinkHost"] = tenantApplicationId.lowercase()
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(signingEnv("STORE_FILE")!!)
                storePassword = signingEnv("STORE_PASSWORD")
                keyAlias = signingEnv("KEY_ALIAS")
                keyPassword = signingEnv("KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Falls back to debug keys for local `flutter run --release` only.
            // build_tenant.py refuses to produce release artifacts without real signing.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    // Build-type source sets have higher priority than `main`, so tenant icons
    // override the default ic_launcher without editing tracked files.
    if (tenantResDir.exists()) {
        sourceSets.matching { it.name in setOf("debug", "profile", "release") }.configureEach {
            res.srcDir(tenantResDir)
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}
