import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/dev/dev_overrides.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

TenantConfig _dedicated() => TenantConfig.fromJson({
      'tenantId': 'ir.nscom.afaqdemo.student',
      'applicationId': 'ir.nscom.afaqdemo.student',
      'appName': 'لیمس(دمو)',
      'appType': 'student',
      'academyCode': '1327',
      'web': {'baseUrl': 'https://my.afaqdemo.nscom.ir/'},
    });

void main() {
  group('acceptsUntrustedCertificate', () {
    test('release builds never accept an untrusted certificate, not even for localhost', () {
      for (final host in ['localhost', '127.0.0.1', '10.0.2.2', '192.168.65.1', 'my.afaqdemo.nscom.ir']) {
        expect(DevOverrides.acceptsUntrustedCertificate(host, debug: false), isFalse, reason: host);
      }
    });

    test('debug builds accept loopback and private-network hosts', () {
      for (final host in [
        'localhost', 'LOCALHOST', '127.0.0.1', '10.0.2.2', '10.1.2.3', '172.16.0.1', '172.31.255.255',
        '192.168.65.1', '169.254.1.1', '::1', '[::1]', 'fd00::1', 'fe80::1',
      ]) {
        expect(DevOverrides.acceptsUntrustedCertificate(host, debug: true), isTrue, reason: host);
      }
    });

    test('debug builds still verify public hosts and DNS names', () {
      for (final host in [
        'my.afaqdemo.nscom.ir', 'api.novin-stage.com', '8.8.8.8', '172.32.0.1', '172.15.0.1',
        '193.168.1.1', '2001:4860::8888', 'localhost.evil.com', '192.168.1.1.nip.io',
      ]) {
        expect(DevOverrides.acceptsUntrustedCertificate(host, debug: true), isFalse, reason: host);
      }
    });
  });

  group('portalUrl / apply', () {
    test('ignored in release builds and when unset', () {
      expect(DevOverrides.portalUrl(debug: false, raw: 'https://192.168.65.1:5173/'), isNull);
      expect(DevOverrides.portalUrl(debug: true, raw: ''), isNull);
    });

    test('must be https, like any tenant portal', () {
      expect(DevOverrides.portalUrl(debug: true, raw: 'http://192.168.65.1:5173/'), isNull);
      expect(DevOverrides.portalUrl(debug: true, raw: 'not a url'), isNull);
      expect(DevOverrides.portalUrl(debug: true, raw: 'https://192.168.65.1:5173/'),
          Uri.parse('https://192.168.65.1:5173/'));
    });

    test('replaces only the dedicated portal; tenant identity and academy are kept', () {
      final tenant = DevOverrides.apply(_dedicated(), portalUrl: Uri.parse('https://192.168.65.1:5173/'));
      final target = tenant.dedicatedTarget!;

      expect(target.baseUri, Uri.parse('https://192.168.65.1:5173/'));
      expect(target.isAllowedHost(Uri.parse('https://192.168.65.1:5173/login')), isTrue);
      expect(target.academyCode, '1327');
      expect(tenant.applicationId, 'ir.nscom.afaqdemo.student');
    });

    test('no override leaves the tenant unchanged', () {
      final original = _dedicated();
      expect(identical(DevOverrides.apply(original, portalUrl: null), original), isTrue);
    });
  });
}
