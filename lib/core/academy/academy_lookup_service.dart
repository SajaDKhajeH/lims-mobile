import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_environment.dart';
import '../portal/portal_url_service.dart';
import 'academy.dart';

/// National Code Lookup (MIGRATION_SPEC.md §3.2 option A).
abstract interface class AcademyLookupService {
  /// Academies the student with [nationalCode] is enrolled in. Empty when
  /// none. Throws [AcademyLookupException] on network/server failure.
  Future<List<Academy>> lookup(String nationalCode);

  /// The HTTP implementation, or one that always fails in a build without
  /// `API_BASE_URL`: the app says so and the student can still scan a QR code.
  factory AcademyLookupService.forEnvironment(AppEnvironment environment) {
    final apiBaseUri = environment.apiBaseUri;
    return apiBaseUri == null ? const _UnconfiguredLookupService() : HttpAcademyLookupService(apiBaseUri: apiBaseUri);
  }
}

class AcademyLookupException implements Exception {
  const AcademyLookupException(this.message);
  final String message;
  @override
  String toString() => 'AcademyLookupException: $message';
}

/// `POST {API_BASE_URL}/api/v1/mobile-application/academies-by-national-code`
/// with `{"nationalCode": "0012345679"}`, anonymous. The answer is an
/// `ApiResult` whose data is `[{customerId, name, portalUrl}, …]`.
///
/// The code travels in the body: addresses end up in the logs of the gateway.
class HttpAcademyLookupService implements AcademyLookupService {
  HttpAcademyLookupService({required this.apiBaseUri, this.client, this.timeout = const Duration(seconds: 15)});

  static const path = 'api/v1/mobile-application/academies-by-national-code';
  static const _serverError = 'خطای سرور. دوباره تلاش کنید یا کیوآر کد آموزشگاه را اسکن کنید.';

  final Uri apiBaseUri;
  final Duration timeout;

  /// Injected in tests (MockClient); otherwise one client per request, closed after it.
  final http.Client? client;

  Uri get requestUri {
    final base = apiBaseUri.path.endsWith('/') ? apiBaseUri : apiBaseUri.replace(path: '${apiBaseUri.path}/');
    return base.resolve(path);
  }

  @override
  Future<List<Academy>> lookup(String nationalCode) async {
    final httpClient = client ?? http.Client();
    final http.Response response;
    try {
      response = await httpClient
          .post(
            requestUri,
            headers: const {'Accept': 'application/json', 'Content-Type': 'application/json'},
            body: jsonEncode({'nationalCode': nationalCode}),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const AcademyLookupException('پاسخی از سرور دریافت نشد. دوباره تلاش کنید.');
    } catch (_) {
      throw const AcademyLookupException('ارتباط با سرور برقرار نشد. اتصال اینترنت را بررسی کنید.');
    } finally {
      if (client == null) httpClient.close();
    }

    final result = _decode(response);
    // Too many requests: the server's own text says what to do.
    if (response.statusCode == 429 && result?['message'] is String) {
      throw AcademyLookupException(result!['message'] as String);
    }
    final data = result?['data'];
    if (response.statusCode != 200 || result?['isSuccess'] != true || data is! List<dynamic>) {
      throw const AcademyLookupException(_serverError);
    }
    return data.whereType<Map<String, dynamic>>().map(_parse).whereType<Academy>().toList();
  }

  static Map<String, dynamic>? _decode(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// Null for an unusable entry, so one bad academy does not hide the others.
  static Academy? _parse(Map<String, dynamic> json) {
    final id = json['customerId'];
    final rawUrl = json['portalUrl'];
    final baseUri = rawUrl is String ? parsePortalUrl(rawUrl) : null;
    if (id is! int || id <= 0 || baseUri == null) return null;
    final name = json['name'];
    return Academy(
      id: '$id',
      name: name is String && name.trim().isNotEmpty ? name.trim() : baseUri.host,
      baseUri: baseUri,
      isVerified: true,
    );
  }
}

class _UnconfiguredLookupService implements AcademyLookupService {
  const _UnconfiguredLookupService();

  @override
  Future<List<Academy>> lookup(String nationalCode) async =>
      throw const AcademyLookupException('جستجو با کد ملی در حال حاضر در دسترس نیست. از اسکن کیوآر کد استفاده کنید.');
}
