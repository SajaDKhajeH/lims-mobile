import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../tenant/tenant_config.dart';
import 'academy.dart';

/// National Code Lookup (MIGRATION_SPEC.md §3.2 option A).
abstract interface class AcademyLookupService {
  /// Academies the student with [nationalCode] is enrolled in. Empty when
  /// none. Throws [AcademyLookupException] on network/server failure.
  Future<List<Academy>> lookup(String nationalCode);

  /// Picks the implementation for a tenant: HTTP when `public.lookupUrl` is
  /// configured, a mock in debug builds otherwise, and an always-failing
  /// stub in release so a misconfigured app says so instead of faking data.
  factory AcademyLookupService.forConfig(PublicConfig config) {
    final uri = config.lookupUri;
    if (uri != null) return HttpAcademyLookupService(uri, config);
    if (kDebugMode) return const MockAcademyLookupService();
    return const _UnconfiguredLookupService();
  }
}

class AcademyLookupException implements Exception {
  const AcademyLookupException(this.message);
  final String message;
  @override
  String toString() => 'AcademyLookupException: $message';
}

/// HTTP implementation.
///
/// ASSUMED CONTRACT (the spec does not define the endpoint yet):
///   GET {lookupUrl}?nationalCode=0012345679
///   200 → [ {id, name, branchCode, logoUrl, baseUrl}, … ]   (or {"items": [...]})
///   404 → no academies
/// Keys may be camelCase or snake_case. Results whose baseUrl falls outside
/// `public.allowedDomains` are dropped.
class HttpAcademyLookupService implements AcademyLookupService {
  HttpAcademyLookupService(this.endpoint, this.config, {http.Client? client})
      : _client = client ?? http.Client();

  final Uri endpoint;
  final PublicConfig config;
  final http.Client _client;

  static const _timeout = Duration(seconds: 15);

  @override
  Future<List<Academy>> lookup(String nationalCode) async {
    final uri = endpoint.replace(queryParameters: {
      ...endpoint.queryParameters,
      'nationalCode': nationalCode,
    });

    final http.Response response;
    try {
      response = await _client.get(uri, headers: {'Accept': 'application/json'}).timeout(_timeout);
    } on TimeoutException {
      throw const AcademyLookupException('پاسخی از سرور دریافت نشد. دوباره تلاش کنید.');
    } catch (_) {
      throw const AcademyLookupException('ارتباط با سرور برقرار نشد. اتصال اینترنت را بررسی کنید.');
    }

    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) {
      throw AcademyLookupException('خطای سرور (${response.statusCode}). دوباره تلاش کنید.');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const AcademyLookupException('پاسخ نامعتبر از سرور دریافت شد.');
    }

    final list = switch (decoded) {
      final List<dynamic> l => l,
      {'items': final List<dynamic> l} => l,
      _ => const <dynamic>[],
    };

    return list
        .whereType<Map<String, dynamic>>()
        .map(Academy.tryParse)
        .whereType<Academy>()
        .where((a) => config.isAllowedAcademyUri(a.baseUri))
        .toList();
  }
}

/// Debug-only stand-in until the real endpoint exists.
/// 0012345679 → one academy; 0499370899 → two academies; anything else → none.
class MockAcademyLookupService implements AcademyLookupService {
  const MockAcademyLookupService();

  @override
  Future<List<Academy>> lookup(String nationalCode) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final demo = Academy(
      id: '1327',
      name: 'آموزشگاه زبان آفاق (دمو)',
      branchCode: '01',
      baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'),
    );
    return switch (nationalCode) {
      '0012345679' => [demo],
      '0499370899' => [
          demo,
          Academy(
            id: '1328',
            name: 'آموزشگاه زبان آفاق - شعبه ۲ (دمو)',
            branchCode: '02',
            baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'),
          ),
        ],
      _ => const [],
    };
  }
}

class _UnconfiguredLookupService implements AcademyLookupService {
  const _UnconfiguredLookupService();

  @override
  Future<List<Academy>> lookup(String nationalCode) async =>
      throw const AcademyLookupException('جستجو با کد ملی در حال حاضر در دسترس نیست. از اسکن کیوآر کد استفاده کنید.');
}
