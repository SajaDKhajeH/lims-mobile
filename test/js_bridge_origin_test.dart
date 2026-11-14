import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/bridge/js_bridge.dart';
import 'package:student_shell/core/payment/payment_link_service.dart';
import 'package:student_shell/core/push/push_service.dart';
import 'package:student_shell/core/storage/session_store.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

/// Regression: on a portal with a non-default port (local dev server :5173) the bootstrap
/// script was never injected, so `window.NativeShell` was missing and logins carried no
/// appPackage/appPlatform (identity ADR-0005).
void main() {
  JsBridge bridgeFor(String baseUrl) {
    final target = PortalTarget(baseUri: Uri.parse(baseUrl), academyCode: '1327');
    final tenant = TenantConfig(
      tenantId: 'ir.nscom.afaqdemo.student',
      applicationId: 'ir.nscom.afaqdemo.student',
      appName: 'لیمس(دمو)',
      appType: TenantAppType.student,
      appMode: AppMode.dedicated,
      tokenStorageKey: 'access_token',
      dedicatedTarget: target,
    );
    return JsBridge(
      tenant: tenant,
      target: target,
      sessionStore: SessionStore(),
      pushService: PushService(),
      paymentLinks: PaymentLinkService(const Stream<Uri>.empty()),
      appVersion: '3.0.0',
    );
  }

  test('default https port: one rule without a port (Android assumes 443)', () {
    final target = PortalTarget(baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'), academyCode: '1327');
    expect(JsBridge.allowedOriginRules(target), {'https://my.afaqdemo.nscom.ir'});
  });

  test('explicit :443 adds no extra rule', () {
    final target = PortalTarget(baseUri: Uri.parse('https://my.afaqdemo.nscom.ir:443/'), academyCode: '1327');
    expect(JsBridge.allowedOriginRules(target), {'https://my.afaqdemo.nscom.ir'});
  });

  test('non-default port: the origin rule carries the port', () {
    final target = PortalTarget(baseUri: Uri.parse('https://192.168.65.1:5173/'), academyCode: '1327');
    expect(JsBridge.allowedOriginRules(target), contains('https://192.168.65.1:5173'));
  });

  test('script is registered for the dev origin and guards on hostname, not host:port', () {
    final script = bridgeFor('https://192.168.65.1:5173/').buildBootstrapScript();

    expect(script.allowedOriginRules, contains('https://192.168.65.1:5173'));
    expect(script.source, contains('location.hostname.toLowerCase()'));
    expect(script.source, isNot(contains('location.host.toLowerCase()')));
  });
}
