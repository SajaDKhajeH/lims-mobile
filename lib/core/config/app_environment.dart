import 'package:flutter/foundation.dart';

/// Build-time values shared by every tenant, injected by
/// build_system/build_tenant.py with `--dart-define` (PLAN_VERSION_CHECK.md §2.5, §2.6).
///
/// A plain `flutter run` has neither value, so the features that need them
/// (the version check) stay off instead of guessing.
@immutable
class AppEnvironment {
  const AppEnvironment({this.buildNumber, this.apiBaseUri});

  static const _buildNumberDefine = String.fromEnvironment('APP_BUILD_NUMBER');
  static const _apiBaseUrlDefine = String.fromEnvironment('API_BASE_URL');

  /// The base CI build number (`--build-number`), never the installed
  /// versionCode: Android adds 1000/2000 to it in per-ABI APKs.
  final int? buildNumber;

  /// Root of the public studentpanel service (the portal's
  /// `VITE_STUDENT_BASE_URL`), without `/api/v1` and without a trailing slash.
  final Uri? apiBaseUri;

  bool get canCheckVersion => buildNumber != null && apiBaseUri != null;

  /// Reads the compile-time defines of this build.
  static AppEnvironment fromDefines() =>
      AppEnvironment.parse(buildNumber: _buildNumberDefine, apiBaseUrl: _apiBaseUrlDefine);

  /// Invalid values are dropped (logged), never fatal: the app must start.
  static AppEnvironment parse({required String buildNumber, required String apiBaseUrl}) {
    final number = int.tryParse(buildNumber.trim());
    if (buildNumber.isNotEmpty && (number == null || number < 1)) {
      debugPrint('AppEnvironment: ignoring APP_BUILD_NUMBER "$buildNumber" (must be a positive integer)');
    }
    return AppEnvironment(
      buildNumber: number != null && number >= 1 ? number : null,
      apiBaseUri: parseApiBaseUrl(apiBaseUrl),
    );
  }

  /// An absolute https URL without query or fragment; the trailing slash is removed.
  static Uri? parseApiBaseUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty || uri.hasQuery || uri.hasFragment) {
      debugPrint('AppEnvironment: ignoring API_BASE_URL "$raw" (must be an absolute https URL)');
      return null;
    }
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return uri.replace(path: path);
  }
}
