import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_shell/core/config/app_environment.dart';
import 'package:student_shell/core/startup/app_startup.dart';
import 'package:student_shell/core/update/app_update.dart';
import 'package:student_shell/core/update/update_launcher.dart';
import 'package:student_shell/core/update/update_prompt_store.dart';
import 'package:student_shell/core/update/version_check_service.dart';

const _package = 'ir.nscom.afaqdemo.student';

/// The envelope studentpanel returns (PLAN_VERSION_CHECK.md §3.1, with the
/// extra `traceId` seen in the local test).
Map<String, dynamic> _envelope(Object? data, {bool isSuccess = true}) => {
      'traceId': '00-unit-trace',
      'isSuccess': isSuccess,
      'message': null,
      'validationErrors': <String, dynamic>{},
      'data': data,
    };

Map<String, dynamic> _data({
  Object? latestBuildNumber = 302,
  Object? isForce = false,
  Object? downloadUrl,
  Object? updateNotes,
  Object? latestVersion = '3.0.2',
}) =>
    {
      'latestVersion': latestVersion,
      'latestBuildNumber': latestBuildNumber,
      'isForce': isForce,
      'downloadUrl': downloadUrl,
      'updateNotes': updateNotes ??
          [
            {'text': 'امکان جدید', 'englishText': 'New feature', 'isFeature': true},
            {'text': 'رفع اشکال', 'englishText': null, 'isFeature': false},
          ],
    };

HttpVersionCheckService _service(MockClient client, {int current = 300, String base = 'https://api.unit.test'}) =>
    HttpVersionCheckService(
      apiBaseUri: AppEnvironment.parseApiBaseUrl(base)!,
      appPackage: _package,
      currentBuildNumber: current,
      client: client,
    );

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json; charset=utf-8'});

class _FakeService implements VersionCheckService {
  _FakeService(this._check);
  final Future<AppUpdate?> Function() _check;
  @override
  Future<AppUpdate?> check() => _check();
}

void main() {
  group('AppEnvironment', () {
    test('reads a build number and an https base URL', () {
      final env = AppEnvironment.parse(buildNumber: '42', apiBaseUrl: 'https://api.unit.test/studentpanel/');
      expect(env.buildNumber, 42);
      expect(env.apiBaseUri.toString(), 'https://api.unit.test/studentpanel');
      expect(env.canCheckVersion, isTrue);
    });

    test('missing or invalid values turn the check off', () {
      for (final (build, url) in [
        ('', 'https://api.unit.test'),
        ('42', ''),
        ('abc', 'https://api.unit.test'),
        ('0', 'https://api.unit.test'),
        ('-3', 'https://api.unit.test'),
        ('42', 'http://api.unit.test'),
        ('42', 'api.unit.test'),
        ('42', 'https://api.unit.test/?x=1'),
      ]) {
        expect(AppEnvironment.parse(buildNumber: build, apiBaseUrl: url).canCheckVersion, isFalse, reason: '$build $url');
      }
    });

    test('no service is created without both values', () {
      expect(VersionCheckService.forEnvironment(const AppEnvironment(), appPackage: _package), isNull);
      expect(
        VersionCheckService.forEnvironment(AppEnvironment(buildNumber: 1, apiBaseUri: Uri.parse('https://a.test')), appPackage: _package),
        isA<HttpVersionCheckService>(),
      );
    });
  });

  group('AppUpdate.fromEnvelope', () {
    test('parses an optional update with notes', () {
      final update = AppUpdate.fromEnvelope(_envelope(_data()), currentBuildNumber: 300)!;
      expect(update.latestVersion, '3.0.2');
      expect(update.latestBuildNumber, 302);
      expect(update.isForce, isFalse);
      expect(update.downloadUri, isNull);
      expect(update.notes.map((n) => n.text), ['امکان جدید', 'رفع اشکال']);
      expect(update.notes.first.englishText, 'New feature');
      expect(update.notes.first.isFeature, isTrue);
      expect(update.notes.last.englishText, isNull);
    });

    test('keeps only an https download URL', () {
      AppUpdate? parse(Object? url) => AppUpdate.fromEnvelope(_envelope(_data(downloadUrl: url)), currentBuildNumber: 1);
      expect(parse('https://cdn.unit.test/app.apk')!.downloadUri.toString(), 'https://cdn.unit.test/app.apk');
      expect(parse('http://cdn.unit.test/app.apk')!.downloadUri, isNull);
      expect(parse('not a url')!.downloadUri, isNull);
      expect(parse(12)!.downloadUri, isNull);
    });

    test('anything but a clear newer build means no update', () {
      AppUpdate? parse(Object? json) => AppUpdate.fromEnvelope(json, currentBuildNumber: 300);
      expect(parse(_envelope(null)), isNull, reason: 'up to date / unknown package');
      expect(parse(_envelope(_data(), isSuccess: false)), isNull);
      expect(parse({'isSuccess': 'true', 'data': _data()}), isNull);
      expect(parse([_data()]), isNull);
      expect(parse(null), isNull);
      expect(parse(_envelope(_data(latestBuildNumber: 300))), isNull, reason: 'same build');
      expect(parse(_envelope(_data(latestBuildNumber: 299))), isNull, reason: 'older build');
      expect(parse(_envelope(_data(latestBuildNumber: '302'))), isNull);
      expect(parse(_envelope(_data(latestBuildNumber: 302.0))), isNull);
      expect(parse(_envelope(_data(isForce: 'true'))), isNull);
      expect(parse(_envelope(_data(isForce: null))), isNull);
      expect(parse(_envelope('not an object')), isNull);
    });

    test('drops malformed notes and tolerates missing notes', () {
      final update = AppUpdate.fromEnvelope(
        _envelope(_data(updateNotes: [
          {'text': '  ', 'isFeature': true},
          'junk',
          {'text': 'ok', 'isFeature': 'yes'},
        ])),
        currentBuildNumber: 1,
      )!;
      expect(update.notes.single.text, 'ok');
      expect(update.notes.single.isFeature, isFalse);
      final noNotes = AppUpdate.fromEnvelope(_envelope({..._data(), 'updateNotes': null}), currentBuildNumber: 1)!;
      expect(noNotes.notes, isEmpty);
    });
  });

  group('HttpVersionCheckService', () {
    test('sends the contract query anonymously and keeps the base path', () async {
      late http.Request sent;
      final service = _service(
        MockClient((request) async {
          sent = request;
          return _json(_envelope(null));
        }),
        base: 'https://api.unit.test/studentpanel/',
      );
      expect(await service.check(), isNull);
      expect(sent.method, 'GET');
      expect(sent.url.scheme, 'https');
      expect(sent.url.host, 'api.unit.test');
      expect(sent.url.path, '/studentpanel/api/v1/mobile-application/version-check');
      expect(sent.url.queryParameters, {'appPackage': _package, 'platform': 'Android', 'currentBuildNumber': '300'});
      expect(sent.headers['Accept'], 'application/json');
      expect(sent.headers.containsKey('Authorization'), isFalse);
    });

    test('returns forced and optional updates', () async {
      final forced = await _service(MockClient((_) async => _json(_envelope(_data(isForce: true))))).check();
      expect(forced!.isForce, isTrue);
      final optional = await _service(MockClient((_) async => _json(_envelope(_data())))).check();
      expect(optional!.isForce, isFalse);
    });

    test('a build at or above the latest gets no update', () async {
      final service = _service(MockClient((_) async => _json(_envelope(_data()))), current: 302);
      expect(await service.check(), isNull);
    });

    test('server errors throw instead of looking like "no update"', () async {
      final failures = <String, MockClient>{
        '400': MockClient((_) async => _json({
              'isSuccess': false,
              'message': 'invalid',
              'validationErrors': {'Platform': ['required']},
            }, 400)),
        '500': MockClient((_) async => _json({'isSuccess': false, 'message': 'error'}, 500)),
        '200 not successful': MockClient((_) async => _json({'isSuccess': false, 'data': null})),
        'not JSON': MockClient((_) async => http.Response('<html>gateway</html>', 200)),
        'network': MockClient((_) async => throw const SocketLikeException()),
      };
      for (final MapEntry(:key, :value) in failures.entries) {
        await expectLater(_service(value).check(), throwsA(isA<VersionCheckException>()), reason: key);
      }
    });

    test('times out', () async {
      final service = HttpVersionCheckService(
        apiBaseUri: Uri.parse('https://api.unit.test'),
        appPackage: _package,
        currentBuildNumber: 1,
        client: MockClient((_) => Completer<http.Response>().future),
        timeout: const Duration(milliseconds: 20),
      );
      await expectLater(service.check(), throwsA(isA<VersionCheckException>()));
    });
  });

  group('checkForUpdate (startup)', () {
    test('is fail-open', () async {
      expect(await checkForUpdate(null), isNull);
      expect(await checkForUpdate(_FakeService(() async => throw const VersionCheckException('down'))), isNull);
      expect(
        await checkForUpdate(_FakeService(() => Completer<AppUpdate?>().future), budget: const Duration(milliseconds: 20)),
        isNull,
      );
      const update = AppUpdate(latestVersion: '3.0.1', latestBuildNumber: 2, isForce: true);
      expect(await checkForUpdate(_FakeService(() async => update)), same(update));
    });

    test('budget does not exceed the FCM wait', () {
      expect(AppStartup.versionCheckBudget <= AppStartup.pushWaitBudget, isTrue);
    });
  });

  group('UpdateLauncher', () {
    const noUrl = AppUpdate(latestVersion: '3.0.1', latestBuildNumber: 2, isForce: false);
    final withUrl = AppUpdate(
      latestVersion: '3.0.1',
      latestBuildNumber: 2,
      isForce: false,
      downloadUri: Uri.parse('https://cdn.unit.test/a.apk'),
    );

    test('download URL first, then Bazaar app, then Bazaar web', () {
      expect(UpdateLauncher.candidates(withUrl, 'Ir.unit.Student').map((u) => u.toString()), [
        'https://cdn.unit.test/a.apk',
        'bazaar://details?id=Ir.unit.Student',
        'https://cafebazaar.ir/app/Ir.unit.Student',
      ]);
      expect(UpdateLauncher.candidates(noUrl, _package).first.scheme, 'bazaar');
    });

    test('falls back when a link cannot be opened', () async {
      final tried = <String>[];
      final launcher = UpdateLauncher(launch: (uri) async {
        tried.add(uri.scheme);
        if (uri.scheme == 'bazaar') throw Exception('no handler');
        return uri.host == 'cafebazaar.ir';
      });
      expect(await launcher.open(withUrl, _package), isTrue);
      expect(tried, ['https', 'bazaar', 'https']);
    });

    test('reports failure when nothing opens', () async {
      final launcher = UpdateLauncher(launch: (_) async => false);
      expect(await launcher.open(noUrl, _package), isFalse);
    });
  });

  test('update gate: force locks, optional opens, payment returns are never interrupted', () {
    const optional = AppUpdate(latestVersion: '3.0.2', latestBuildNumber: 302, isForce: false);
    const forced = AppUpdate(latestVersion: '3.0.2', latestBuildNumber: 302, isForce: true);
    expect(resolveUpdateGate(null, openedByPayment: false), UpdateGate.none);
    expect(resolveUpdateGate(forced, openedByPayment: false), UpdateGate.force);
    expect(resolveUpdateGate(optional, openedByPayment: false), UpdateGate.optional);
    expect(resolveUpdateGate(forced, openedByPayment: true), UpdateGate.none);
    expect(resolveUpdateGate(optional, openedByPayment: true), UpdateGate.none);
  });

  test('optional dialog: postponed per build, never for forced updates', () {
    const optional = AppUpdate(latestVersion: '3.0.2', latestBuildNumber: 302, isForce: false);
    const forced = AppUpdate(latestVersion: '3.0.2', latestBuildNumber: 302, isForce: true);
    expect(shouldOfferOptionalUpdate(optional, null), isTrue);
    expect(shouldOfferOptionalUpdate(optional, 302), isFalse);
    expect(shouldOfferOptionalUpdate(optional, 301), isTrue, reason: 'a newer release asks again');
    expect(shouldOfferOptionalUpdate(forced, null), isFalse);
  });
}

class SocketLikeException implements Exception {
  const SocketLikeException();
}
