import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/bridge/js_bridge.dart';
import 'package:student_shell/core/payment/payment_link_service.dart';
import 'package:student_shell/core/push/push_service.dart';
import 'package:student_shell/core/storage/session_store.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

/// The portal reads `window.NativeShell.applicationId` and `.platform` and sends them with the
/// login request; Identity turns them into the `app_package` / `app_platform` JWT claims
/// (identity ADR-0005, portal `src/utils/get-app-client.ts`). Renaming or dropping these keys
/// silently turns every app login into a "web" login, so they are pinned here.
void main() {
  test('NativeShell exposes applicationId and platform for the login claims', () {
    final tenant = TenantConfig.fromJson({
      'tenantId': 'ir.nscom.afaqdemo.student',
      'applicationId': 'ir.nscom.afaqdemo.student',
      'appName': 'لیمس(دمو)',
      'appType': 'student',
      'academyCode': '1327',
    });
    final bridge = JsBridge(
      tenant: tenant,
      target: PortalTarget(baseUri: Uri.parse('https://192.168.65.1:5173/'), academyCode: tenant.academyCode!),
      sessionStore: SessionStore(),
      pushService: PushService(),
      paymentLinks: PaymentLinkService(const Stream<Uri>.empty()),
      appVersion: '3.0.0',
    );

    final source = bridge.buildBootstrapScript().source;
    final match = RegExp(r'window\.NativeShell = Object\.freeze\((\{.*?\})\);').firstMatch(source);
    expect(match, isNotNull, reason: 'NativeShell assignment not found in the bootstrap script');

    final info = jsonDecode(match!.group(1)!) as Map<String, dynamic>;
    expect(info['applicationId'], 'ir.nscom.afaqdemo.student');
    // Flutter's TargetPlatform.name; the portal and Identity normalize it (e.g. iOS -> ios).
    expect(info['platform'], isA<String>());
    expect((info['platform'] as String).toLowerCase(), anyOf('android', 'ios', 'linux', 'macos', 'windows', 'fuchsia'));
    expect(info['version'], greaterThanOrEqualTo(3));
  });
}
