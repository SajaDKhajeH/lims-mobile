import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/app_environment.dart';
import 'app_update.dart';

/// Asks the public studentpanel service whether a newer release is published
/// (PLAN_VERSION_CHECK.md §3.1).
abstract interface class VersionCheckService {
  /// The available update, or null when the installed build is up to date or
  /// the package is not registered. Throws [VersionCheckException] when the
  /// server could not answer; callers at startup treat that as "no update".
  Future<AppUpdate?> check();

  /// The HTTP implementation, or null when this build has no
  /// `APP_BUILD_NUMBER` or `API_BASE_URL` (then no request is sent).
  static VersionCheckService? forEnvironment(AppEnvironment environment, {required String appPackage}) {
    final buildNumber = environment.buildNumber;
    final apiBaseUri = environment.apiBaseUri;
    if (buildNumber == null || apiBaseUri == null || appPackage.isEmpty) return null;
    return HttpVersionCheckService(apiBaseUri: apiBaseUri, appPackage: appPackage, currentBuildNumber: buildNumber);
  }
}

class VersionCheckException implements Exception {
  const VersionCheckException(this.message);
  final String message;
  @override
  String toString() => 'VersionCheckException: $message';
}

/// `GET {API_BASE_URL}/api/v1/mobile-application/version-check`, anonymous.
class HttpVersionCheckService implements VersionCheckService {
  HttpVersionCheckService({
    required this.apiBaseUri,
    required this.appPackage,
    required this.currentBuildNumber,
    this.client,
    this.timeout = const Duration(seconds: 10),
  });

  /// The API identifies an app by its package and platform together.
  static String get platform => defaultTargetPlatform == TargetPlatform.iOS ? 'Ios' : 'Android';

  static const path = 'api/v1/mobile-application/version-check';

  final Uri apiBaseUri;

  /// The tenant's applicationId (iOS: bundle id), case-sensitive.
  final String appPackage;
  final int currentBuildNumber;
  final Duration timeout;

  /// Injected in tests (MockClient); otherwise one client per check, closed after it.
  final http.Client? client;

  Uri get requestUri {
    final base = apiBaseUri.path.endsWith('/') ? apiBaseUri : apiBaseUri.replace(path: '${apiBaseUri.path}/');
    return base.resolve(path).replace(queryParameters: {
      'appPackage': appPackage,
      'platform': platform,
      'currentBuildNumber': '$currentBuildNumber',
    });
  }

  @override
  Future<AppUpdate?> check() async {
    final httpClient = client ?? http.Client();
    final http.Response response;
    try {
      response = await httpClient.get(requestUri, headers: const {'Accept': 'application/json'}).timeout(timeout);
    } on TimeoutException {
      throw const VersionCheckException('timeout');
    } catch (e) {
      throw VersionCheckException('network error: ${e.runtimeType}');
    } finally {
      if (client == null) httpClient.close();
    }

    if (response.statusCode != 200) {
      throw VersionCheckException('HTTP ${response.statusCode}');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const VersionCheckException('response is not JSON');
    }
    if (decoded is! Map<String, dynamic> || decoded['isSuccess'] != true) {
      throw const VersionCheckException('unsuccessful ApiResult');
    }
    return AppUpdate.fromEnvelope(decoded, currentBuildNumber: currentBuildNumber);
  }
}
