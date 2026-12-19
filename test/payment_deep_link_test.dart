import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/bridge/js_bridge.dart';
import 'package:student_shell/bridge/payment_result_dispatcher.dart';
import 'package:student_shell/core/payment/payment_deep_link.dart';
import 'package:student_shell/core/payment/payment_link_service.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

const _afaq = 'ir.nscom.afaqdemo.student';
const _lims = 'ir.nscom.lims.student';
final _now = DateTime.utc(2026, 11, 7, 12);

PaymentResult? _parse(String link, {String applicationId = _afaq}) =>
    PaymentDeepLink.parse(Uri.parse(link), applicationId: applicationId, now: _now);

void main() {
  group('PaymentDeepLink.parse', () {
    test('parses status and tracking for this tenant', () {
      final r = _parse('lims://$_afaq/payment?status=SUCCESS&tracking=TRX-12_ab');
      expect(r!.status, 'success');
      expect(r.trackingCode, 'TRX-12_ab');
      expect(r.receivedAt, _now);
      expect(r.toJson()['verified'], isFalse);
    });

    test('parses session and synced from the portal receipt bounce', () {
      const session = '3F2504E0-4F89-11D3-9A0C-0305E82C3301';
      final r = _parse('lims://$_afaq/payment?status=success&tracking=98765&session=$session&synced=False');
      expect(r!.session, session.toLowerCase());
      expect(r.synced, isFalse);
      expect(_parse('lims://$_afaq/payment?status=failed&session=$session&synced=true')!.synced, isTrue);
      expect(_parse('lims://$_afaq/payment?status=failed')!.session, isNull);
      expect(_parse('lims://$_afaq/payment?status=failed')!.synced, isNull);
    });

    test('rejects a malformed session or synced value', () {
      expect(_parse('lims://$_afaq/payment?status=success&session=not-a-guid'), isNull);
      expect(_parse('lims://$_afaq/payment?status=success&session=%3Cscript%3E'), isNull);
      expect(_parse('lims://$_afaq/payment?status=success&synced=yes'), isNull);
    });

    test('tracking is optional; trailing slash on the path is accepted', () {
      expect(_parse('lims://$_afaq/payment?status=cancelled')!.trackingCode, isNull);
      expect(_parse('lims://$_afaq/payment/?status=failed')!.status, 'failed');
    });

    test('tenant isolation: another tenant\'s link is rejected', () {
      expect(_parse('lims://$_lims/payment?status=success&tracking=1'), isNull);
      expect(_parse('lims://$_afaq/payment?status=success', applicationId: _lims), isNull);
      // Look-alike hosts.
      expect(_parse('lims://$_afaq.evil/payment?status=success'), isNull);
      expect(_parse('lims://evil.$_afaq/payment?status=success'), isNull);
    });

    test('host comparison is case-insensitive (mixed-case legacy ids)', () {
      expect(_parse('lims://ir.shimamehr.parent/payment?status=success', applicationId: 'Ir.shimamehr.parent'),
          isNotNull);
    });

    test('rejects other schemes, paths, ports and credentials', () {
      expect(_parse('https://$_afaq/payment?status=success'), isNull);
      expect(_parse('lims://$_afaq/paymentx?status=success'), isNull);
      expect(_parse('lims://$_afaq/payment/extra?status=success'), isNull);
      expect(_parse('lims://$_afaq/?status=success'), isNull);
      expect(_parse('lims://$_afaq:99/payment?status=success'), isNull);
      expect(_parse('lims://user@$_afaq/payment?status=success'), isNull);
    });

    test('rejects missing or malformed parameters (no script/HTML through)', () {
      expect(_parse('lims://$_afaq/payment'), isNull);
      expect(_parse('lims://$_afaq/payment?status='), isNull);
      expect(_parse('lims://$_afaq/payment?status=%3Cscript%3E'), isNull);
      expect(_parse("lims://$_afaq/payment?status=success&tracking=1');alert(1);//"), isNull);
      expect(_parse('lims://$_afaq/payment?status=${'a' * 33}'), isNull);
      expect(_parse('lims://$_afaq/payment?status=ok&tracking=${'1' * 65}'), isNull);
    });

    test('callback URI matches the manifest host (lowercase) and round-trips', () {
      final uri = paymentCallbackUri('Ir.shimamehr.parent');
      expect(uri.toString(), 'lims://ir.shimamehr.parent/payment');
      final link = uri.replace(queryParameters: {'status': 'success', 'tracking': 'A1'});
      expect(PaymentDeepLink.parse(link, applicationId: 'Ir.shimamehr.parent'), isNotNull);
    });
  });

  group('PaymentLinkService', () {
    late StreamController<Uri> links;
    late DateTime clock;
    late PaymentLinkService service;

    setUp(() {
      links = StreamController<Uri>();
      clock = _now;
      service = PaymentLinkService(links.stream, clock: () => clock)..start();
    });

    tearDown(() async {
      await service.dispose();
      await links.close();
    });

    Future<void> send(String link) async {
      links.add(Uri.parse(link));
      await Future<void>.delayed(Duration.zero);
    }

    test('buffers the cold-start link until the tenant is known', () async {
      await send('lims://$_afaq/payment?status=success&tracking=T1');
      expect(service.pending.value, isNull);

      service.bindTenant(_afaq);
      expect(service.pending.value!.trackingCode, 'T1');
    });

    test('drops links for other tenants and invalid links', () async {
      service.bindTenant(_afaq);
      await send('lims://$_lims/payment?status=success&tracking=FOREIGN');
      await send('lims://$_afaq/payment?status=%3Cx%3E');
      expect(service.pending.value, isNull);
    });

    test('consume returns a result exactly once', () async {
      service.bindTenant(_afaq);
      await send('lims://$_afaq/payment?status=success&tracking=T1');
      expect(service.consume()!.trackingCode, 'T1');
      expect(service.consume(), isNull);
    });

    test('latest link wins', () async {
      service.bindTenant(_afaq);
      await send('lims://$_afaq/payment?status=failed&tracking=T1');
      await send('lims://$_afaq/payment?status=success&tracking=T2');
      expect(service.consume()!.trackingCode, 'T2');
    });

    test('stale results expire', () async {
      service.bindTenant(_afaq);
      await send('lims://$_afaq/payment?status=success&tracking=T1');
      clock = clock.add(PaymentLinkService.maxAge + const Duration(seconds: 1));
      expect(service.consume(), isNull);
    });

    test('clear() (academy switch) drops the pending result', () async {
      service.bindTenant(_afaq);
      await send('lims://$_afaq/payment?status=success&tracking=T1');
      service.clear();
      expect(service.consume(), isNull);
    });
  });

  group('PaymentResultDispatcher', () {
    final portal = PortalTarget(baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'), academyCode: '1327');

    late StreamController<Uri> links;
    late PaymentLinkService service;
    late List<String> scripts;
    Uri? currentUrl;
    late PaymentResultDispatcher dispatcher;

    setUp(() {
      links = StreamController<Uri>();
      service = PaymentLinkService(links.stream, clock: () => _now)
        ..start()
        ..bindTenant(_afaq);
      scripts = [];
      currentUrl = Uri.parse('https://my.afaqdemo.nscom.ir/finance');
      dispatcher = PaymentResultDispatcher(
        target: portal,
        paymentLinks: service,
        currentUrl: () async => currentUrl,
        runScript: (s) async => scripts.add(s),
      );
    });

    tearDown(() async {
      await service.dispose();
      await links.close();
    });

    Future<void> pay([String tracking = 'T1']) async {
      links.add(Uri.parse('lims://$_afaq/payment?status=success&tracking=$tracking'));
      await Future<void>.delayed(Duration.zero);
    }

    test('waits for the page to load, then delivers once', () async {
      await pay();
      await dispatcher.deliver(); // page not loaded yet
      expect(scripts, isEmpty);

      await dispatcher.onPageLoaded();
      expect(scripts, hasLength(1));
      await dispatcher.onPageLoaded(); // reload: nothing pending any more
      expect(scripts, hasLength(1));
    });

    test('delivers immediately when the page is already loaded', () async {
      await dispatcher.onPageLoaded();
      await pay();
      await dispatcher.deliver();
      expect(scripts, hasLength(1));
    });

    test('never delivers to a foreign page; result stays pending for the portal', () async {
      await pay();
      currentUrl = Uri.parse('https://bank-gateway.example.com/pay');
      await dispatcher.onPageLoaded();
      expect(scripts, isEmpty);
      expect(service.pending.value, isNotNull);

      currentUrl = Uri.parse('https://my.afaqdemo.nscom.ir/finance');
      await dispatcher.onPageLoaded();
      expect(scripts, hasLength(1));
    });

    test('a load in progress blocks delivery until it finishes', () async {
      await dispatcher.onPageLoaded();
      dispatcher.onPageLoading();
      await pay();
      await dispatcher.deliver();
      expect(scripts, isEmpty);
    });

    test('event script carries a JSON payload with verified=false', () async {
      await pay('T-9');
      await dispatcher.onPageLoaded();
      final script = scripts.single;
      expect(script, startsWith("window.dispatchEvent(new CustomEvent('${JsBridge.paymentEventName}', { detail: "));
      final json = script.substring(script.indexOf('detail: ') + 8, script.lastIndexOf(' }));'));
      expect(jsonDecode(json), {
        'status': 'success',
        'tracking': 'T-9',
        'session': null,
        'synced': null,
        'receivedAt': '2026-11-07T12:00:00.000Z',
        'verified': false,
      });
    });
  });
}
