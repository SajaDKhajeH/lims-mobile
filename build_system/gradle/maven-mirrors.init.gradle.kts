// Gradle init script: adds Maven mirrors as FALLBACK repositories to every
// build, including Flutter's own included build (flutter_tools/gradle), which
// resolves AGP from plain google() and cannot be edited from this project.
//
// Why: dl.google.com (Google Maven) returns 404 for every artifact from our
// network, which surfaces as
//   Plugin [id: 'com.android.application', version: '9.0.1'] was not found
// even though the version exists.
//
// Dependency mirrors are appended AFTER the repositories each build declares,
// so official sources win where reachable. Plugin mirrors are the exception:
// they must be registered before settings evaluation (see beforeSettings).
//
// Default mirror: maven.myket.ir (proxies Google Maven + Maven Central; verified
// to serve AGP 9.0.1, the google-services plugin, androidx and Kotlin).
// Override with GRADLE_MAVEN_MIRRORS=url1,url2.
//
// Scope: NOT installed machine-wide. build_system/build_tenant.py runs every
// flutter command with a private GRADLE_USER_HOME (build_system/.gradle-home)
// whose init.d/ contains this file. flutter build has no way to forward -I to
// Gradle for apk/appbundle, and init.d in GRADLE_USER_HOME is the equivalent.

val mirrorUrls: List<String> =
    (System.getenv("GRADLE_MAVEN_MIRRORS")
        ?: "https://maven.myket.ir")
        .split(',')
        .map { it.trim().trimEnd('/') }
        .filter { it.isNotEmpty() }

fun RepositoryHandler.appendMirrors() {
    mirrorUrls.forEachIndexed { index, url ->
        val alreadyPresent = any { repo ->
            repo is MavenArtifactRepository && repo.url.toString().trimEnd('/') == url
        }
        if (!alreadyPresent) {
            maven {
                name = "mavenMirror$index"
                setUrl(url)
            }
        }
    }
}

// Captured from settings so project-level repos are not added where the build
// forbids them (Flutter's included build uses FAIL_ON_PROJECT_REPOS).
var projectReposAllowed = true

// Plugin repositories MUST be registered before the settings script runs:
// the settings `plugins { }` block (where AGP is declared) is resolved during
// settings evaluation, so settingsEvaluated is too late. Consequence: for
// plugin resolution only, mirrors come BEFORE the repositories declared in
// settings.gradle.kts.
gradle.beforeSettings {
    pluginManagement.repositories.appendMirrors()
}

gradle.settingsEvaluated {
    // A pluginManagement list holding only our mirrors would drop Gradle's
    // implicit default (the Plugin Portal), which builds without their own
    // pluginManagement block (e.g. Flutter's included build) rely on for
    // build-script plugins. Restore it.
    val pluginRepos = pluginManagement.repositories
    if (pluginRepos.none { it.name == "Gradle Central Plugin Repository" }) {
        pluginRepos.gradlePluginPortal()
    }
    dependencyResolutionManagement.repositories.appendMirrors()

    projectReposAllowed =
        dependencyResolutionManagement.repositoriesMode.get() != RepositoriesMode.FAIL_ON_PROJECT_REPOS
}

gradle.projectsLoaded {
    allprojects {
        // buildscript {} classpath (legacy Flutter plugins still declare AGP here).
        buildscript.repositories.appendMirrors()
        if (projectReposAllowed) {
            // Appended once the project has declared its own repos, so mirrors
            // stay last in the resolution order.
            afterEvaluate { repositories.appendMirrors() }
        }
    }
}
