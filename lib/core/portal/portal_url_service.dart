import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_environment.dart';

/// Asks the public studentpanel service for the portal address of the academy
/// this dedicated app belongs to, so an academy can change its domain without
/// a new build.
abstract interface class PortalUrlService {
  /// The portal address, or null when the server says the academy has none.
  /// Throws [PortalUrlException] when the server gave no usable answer.
  Future<Uri?> fetch(String academyCode);

  /// The HTTP implementation, or null when this build has no `API_BASE_URL`.
  static PortalUrlService? forEnvironment(AppEnvironment environment) {
    final apiBaseUri = environment.apiBaseUri;
    return apiBaseUri == null ? null : HttpPortalUrlService(apiBaseUri: apiBaseUri);
  }
}

class PortalUrlException implements Exception {
  const PortalUrlException(this.message);
  final String message;
  @override
  String toString() => 'PortalUrlException: $message';
}

/// The host of this address is trusted with the user's token, camera and
/// microphone, so only `https://<host>` is accepted: no user info, port, path,
/// query or fragment. Returns null for anything else.
Uri? parsePortalUrl(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  if (uri.userInfo.isNotEmpty || uri.port != 443 || uri.hasQuery || uri.hasFragment) return null;
  if (uri.path.isNotEmpty && uri.path != '/') return null;
  return Uri(scheme: 'https', host: uri.host, path: '/');
}

/// `GET {API_BASE_URL}/api/v1/mobile-application/portal-url?customerId=`, anonymous.
class HttpPortalUrlService implements PortalUrlService {
  HttpPortalUrlService({required this.apiBaseUri, this.client, this.timeout = const Duration(seconds: 10)});

  static const path = 'api/v1/mobile-application/portal-url';

  final Uri apiBaseUri;
  final Duration timeout;

  /// Injected in tests (MockClient); otherwise one client per request, closed after it.
  final http.Client? client;

  Uri requestUri(String academyCode) {
    final base = apiBaseUri.path.endsWith('/') ? apiBaseUri : apiBaseUri.replace(path: '${apiBaseUri.path}/');
    return base.resolve(path).replace(queryParameters: {'customerId': academyCode});
  }

  @override
  Future<Uri?> fetch(String academyCode) async {
    final httpClient = client ?? http.Client();
    final http.Response response;
    try {
      response = await httpClient
          .get(requestUri(academyCode), headers: const {'Accept': 'application/json'}).timeout(timeout);
    } on TimeoutException {
      throw const PortalUrlException('timeout');
    } catch (e) {
      throw PortalUrlException('network error: ${e.runtimeType}');
    } finally {
      if (client == null) httpClient.close();
    }

    if (response.statusCode != 200) {
      throw PortalUrlException('HTTP ${response.statusCode}');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const PortalUrlException('response is not JSON');
    }
    // `data` must be present: only an explicit null means "no portal".
    if (decoded is! Map<String, dynamic> || decoded['isSuccess'] != true || !decoded.containsKey('data')) {
      throw const PortalUrlException('unsuccessful ApiResult');
    }
    final data = decoded['data'];
    if (data == null) return null;
    final raw = data is Map<String, dynamic> ? data['portalUrl'] : null;
    final uri = raw is String ? parsePortalUrl(raw) : null;
    if (uri == null) throw const PortalUrlException('invalid portal address');
    return uri;
  }
}
