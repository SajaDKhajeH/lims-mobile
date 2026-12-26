import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:student_shell/core/config/app_environment.dart';
import 'package:student_shell/core/portal/portal_resolver.dart';
import 'package:student_shell/core/portal/portal_url_service.dart';
import 'package:student_shell/core/portal/portal_url_store.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/networking/connectivity_service.dart';
import 'package:student_shell/ui/shell/portal_unavailable_screen.dart';

const _tenant = TenantConfig(
  tenantId: 'ir.unit.student',
  applicationId: 'ir.unit.student',
  appName: 'واحد',
  appType: TenantAppType.student,
  appMode: AppMode.dedicated,
  tokenStorageKey: 'access_token',
  academyCode: '1327',
  extraHosts: {'cdn.unit.test'},
);

final _old = Uri.parse('https://my.old.test/');
final _new = Uri.parse('https://my.new.test/');

/// The envelope studentpanel returned in the local run.
http.Response _json(Object? data, {bool isSuccess = true, int status = 200}) => http.Response.bytes(
      utf8.encode(jsonEncode(
          {'data': data, 'message': null, 'validationErrors': {}, 'isSuccess': isSuccess, 'traceId': 'unit'})),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

HttpPortalUrlService _service(Future<http.Response> Function(http.Request) handler,
        {String base = 'https://api.unit.test'}) =>
    HttpPortalUrlService(apiBaseUri: AppEnvironment.parseApiBaseUrl(base)!, client: MockClient(handler));

class _FakeService implements PortalUrlService {
  _FakeService(this._fetch);
  final Future<Uri?> Function() _fetch;
  int calls = 0;
  @override
  Future<Uri?> fetch(String academyCode) {
    calls++;
    expect(academyCode, '1327');
    return _fetch();
  }
}

class _FakeStore implements PortalUrlStore {
  _FakeStore([this.value]);
  Uri? value;
  @override
  Future<Uri?> load() async => value;
  @override
  Future<void> save(Uri uri) async => value = uri;
  @override
  Future<void> clear() async => value = null;
}

class _FakeConnectivity extends ConnectivityService {
  bool online = true;
  @override
  bool get isOnline => online;
  void set(bool value) {
    online = value;
    notifyListeners();
  }
}

Uri _uriOf(PortalResolution r) => (r as PortalFound).target.baseUri;
PortalNotFoundReason _reasonOf(PortalResolution r) => (r as PortalNotFound).reason;

void main() {
  group('parsePortalUrl', () {
    test('accepts only a plain https host', () {
      for (final raw in ['https://my.unit.test', 'https://my.unit.test/', ' https://MY.unit.test:443/ ']) {
        expect(parsePortalUrl(raw), Uri.parse('https://my.unit.test/'), reason: raw);
      }
    });

    test('rejects everything else', () {
      for (final raw in [
        '', 'my.unit.test', 'http://my.unit.test', 'https://', 'https://user@my.unit.test',
        'https://my.unit.test@evil.test', 'https://my.unit.test:8443', 'https://my.unit.test/path',
        'https://my.unit.test/?a=1', 'https://my.unit.test/#x', 'javascript:alert(1)',
      ]) {
        expect(parsePortalUrl(raw), isNull, reason: raw);
      }
    });
  });

  group('HttpPortalUrlService', () {
    test('asks for the customer below the API root and returns the address', () async {
      late http.Request sent;
      final service = _service((r) async {
        sent = r;
        return _json({'portalUrl': 'https://my.unit.test'});
      }, base: 'https://api.unit.test/studentpanel/');

      expect(await service.fetch('1327'), Uri.parse('https://my.unit.test/'));
      expect(sent.url.toString(),
          'https://api.unit.test/studentpanel/api/v1/mobile-application/portal-url?customerId=1327');
      expect(sent.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
    });

    test('an explicit null means the academy has no portal', () async {
      expect(await _service((_) async => _json(null)).fetch('1327'), isNull);
    });

    test('anything else is a failure, never "no portal"', () async {
      final responses = <String, http.Response>{
        '404': _json(null, isSuccess: false, status: 404),
        '500': _json(null, status: 500),
        'isSuccess false': _json(null, isSuccess: false),
        'no data key': http.Response('{"isSuccess":true}', 200),
        'html': http.Response('<html></html>', 200),
        'untrusted address': _json({'portalUrl': 'http://my.unit.test'}),
        'missing address': _json(<String, dynamic>{}),
        'wrong type': _json({'portalUrl': 5}),
      };
      for (final MapEntry(:key, :value) in responses.entries) {
        await expectLater(_service((_) async => value).fetch('1327'), throwsA(isA<PortalUrlException>()), reason: key);
      }
      await expectLater(_service((_) async => throw http.ClientException('down')).fetch('1327'),
          throwsA(isA<PortalUrlException>()));
    });

    test('is off without API_BASE_URL', () {
      expect(PortalUrlService.forEnvironment(const AppEnvironment(buildNumber: 300)), isNull);
      // The build number is not needed, unlike the version check.
      expect(PortalUrlService.forEnvironment(AppEnvironment(apiBaseUri: Uri.parse('https://api.unit.test'))), isNotNull);
    });
  });

  group('PortalResolver', () {
    PortalResolver resolver(PortalUrlService? service, PortalUrlStore store, {Uri? overrideUri}) => PortalResolver(
          service: service,
          store: store,
          overrideUri: overrideUri,
          budget: const Duration(milliseconds: 20),
          firstRunBudget: const Duration(milliseconds: 200),
        );

    test('a changed address is used at once and saved', () async {
      final store = _FakeStore(_old);
      final result = await resolver(_FakeService(() async => _new), store).resolve(_tenant);

      final target = (result as PortalFound).target;
      expect(target.baseUri, _new);
      expect(target.academyCode, '1327');
      expect(target.allowedHosts, {'my.new.test', 'cdn.unit.test'}, reason: 'the old host is no longer trusted');
      expect(store.value, _new);
    });

    test('server failure → saved address', () async {
      final store = _FakeStore(_old);
      final service = _FakeService(() async => throw const PortalUrlException('down'));
      expect(_uriOf(await resolver(service, store).resolve(_tenant)), _old);
      expect(store.value, _old);
    });

    test('slow server → saved address now, late answer saved for the next start', () async {
      final store = _FakeStore(_old);
      final answer = Completer<Uri?>();
      expect(_uriOf(await resolver(_FakeService(() => answer.future), store).resolve(_tenant)), _old);
      answer.complete(_new);
      await pumpEventQueue();
      expect(store.value, _new);
    });

    test('first start waits longer, because nothing is saved', () async {
      final service = _FakeService(() => Future.delayed(const Duration(milliseconds: 60), () => _new));
      expect(_uriOf(await resolver(service, _FakeStore()).resolve(_tenant)), _new);
    });

    test('first start without an answer → unreachable', () async {
      final service = _FakeService(() async => throw const PortalUrlException('down'));
      expect(_reasonOf(await resolver(service, _FakeStore()).resolve(_tenant)), PortalNotFoundReason.unreachable);
      expect(_reasonOf(await resolver(null, _FakeStore()).resolve(_tenant)), PortalNotFoundReason.unreachable);
    });

    test('server says there is no portal → not configured, and the saved address is forgotten', () async {
      final store = _FakeStore(_old);
      final result = await resolver(_FakeService(() async => null), store).resolve(_tenant);
      expect(_reasonOf(result), PortalNotFoundReason.notConfigured);
      expect(store.value, isNull);
    });

    test('debug override skips the server and the store', () async {
      final dev = Uri.parse('https://192.168.65.1:5173/');
      final store = _FakeStore(_old);
      final service = _FakeService(() async => _new);
      expect(_uriOf(await resolver(service, store, overrideUri: dev).resolve(_tenant)), dev);
      expect(service.calls, 0);
      expect(store.value, _old);
    });
  });

  group('PortalUnavailableScreen', () {
    Future<List<PortalTarget>> pump(WidgetTester tester, _FakeConnectivity connectivity,
        Future<PortalResolution> Function() resolve,
        {PortalNotFoundReason reason = PortalNotFoundReason.unreachable}) async {
      final opened = <PortalTarget>[];
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PortalUnavailableScreen(
            reason: reason,
            connectivity: connectivity,
            resolve: resolve,
            onFound: opened.add,
          ),
        ),
      ));
      return opened;
    }

    final found = PortalFound(PortalTarget(baseUri: _new, academyCode: '1327'));

    testWidgets('retry opens the portal once the address is known', (tester) async {
      final answer = Completer<PortalResolution>();
      final opened = await pump(tester, _FakeConnectivity(), () => answer.future);

      await tester.tap(find.text('تلاش مجدد'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);

      answer.complete(found);
      await tester.pump();
      expect(opened.single.baseUri, _new);
    });

    testWidgets('a failed retry can be repeated and updates the message', (tester) async {
      final opened = await pump(tester, _FakeConnectivity(),
          () async => const PortalNotFound(PortalNotFoundReason.notConfigured));
      expect(find.textContaining('با آموزشگاه تماس بگیرید'), findsNothing);

      await tester.tap(find.text('تلاش مجدد'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('با آموزشگاه تماس بگیرید'), findsOneWidget);
      expect(find.text('تلاش مجدد'), findsOneWidget);
      expect(opened, isEmpty);
    });

    testWidgets('retries by itself when the network comes back', (tester) async {
      final connectivity = _FakeConnectivity()..online = false;
      final opened = await pump(tester, connectivity, () async => found);
      expect(find.text('اتصال اینترنت برقرار نیست'), findsOneWidget);

      connectivity.set(true);
      await tester.pump();
      expect(opened, hasLength(1));
    });
  });
}
