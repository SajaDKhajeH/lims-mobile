import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/academy/academy.dart';
import 'package:student_shell/core/academy/academy_lookup_service.dart';
import 'package:student_shell/core/academy/academy_qr_parser.dart';
import 'package:student_shell/core/academy/national_code.dart';
import 'package:student_shell/core/portal/portal_resolver.dart';
import 'package:student_shell/core/startup/app_startup.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

const _public = PublicConfig(allowedDomains: ['nscom.ir']);

final _publicTenant = TenantConfig(
  tenantId: 'ir.nscom.lims.student',
  applicationId: 'ir.nscom.lims.student',
  appName: 'لیمس',
  appType: TenantAppType.student,
  appMode: AppMode.public,
  tokenStorageKey: 'access_token',
  publicConfig: _public,
);

const _dedicatedTenant = TenantConfig(
  tenantId: 'ir.nscom.afaqdemo.student',
  applicationId: 'ir.nscom.afaqdemo.student',
  appName: 'آفاق',
  appType: TenantAppType.student,
  appMode: AppMode.dedicated,
  tokenStorageKey: 'access_token',
  academyCode: '1327',
);

final _academy = Academy(id: '1327', name: 'آفاق', baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'));

void main() {
  group('NationalCode', () {
    test('accepts valid codes (both checksum branches)', () {
      expect(NationalCode.isValid('0012345679'), isTrue); // r = 2 → check = 11 − r
      expect(NationalCode.isValid('0499370899'), isTrue);
      expect(NationalCode.isValid('0000000011'), isFalse); // r = 2 → check must be 9
      expect(NationalCode.isValid('1000000001'), isTrue); // r = 10 → check = 1
      expect(NationalCode.isValid('0000200001'), isTrue); // 2×6 = 12, r = 1 → check = r
    });

    test('rejects wrong checksum, length and repeated digits', () {
      expect(NationalCode.isValid('0012345678'), isFalse);
      expect(NationalCode.isValid('001234567'), isFalse);
      expect(NationalCode.isValid('00123456790'), isFalse);
      expect(NationalCode.isValid('1111111111'), isFalse);
      expect(NationalCode.isValid('0000000000'), isFalse);
    });

    test('normalizes Persian and Arabic-Indic digits', () {
      expect(NationalCode.normalize('۰۰۱۲۳۴۵۶۷۹'), '0012345679');
      expect(NationalCode.normalize('٠٠١٢٣٤٥٦٧٩'), '0012345679');
      expect(NationalCode.normalize('001-234 5679'), '0012345679');
      expect(NationalCode.isValid('۰۰۱۲۳۴۵۶۷۹'), isTrue);
    });

    test('validator messages', () {
      expect(NationalCode.validate(''), isNotNull);
      expect(NationalCode.validate('123'), 'کد ملی باید ۱۰ رقم باشد');
      expect(NationalCode.validate('0012345678'), 'کد ملی وارد شده معتبر نیست');
      expect(NationalCode.validate('0012345679'), isNull);
    });
  });

  group('AcademyQrParser', () {
    const parser = AcademyQrParser(_public);

    test('accepts an allowed portal URL and normalizes to its root', () {
      final result = parser.parse('https://my.afaqdemo.nscom.ir/login?x=1#y');
      expect(result, isA<AcademyQrValid>());
      expect((result as AcademyQrValid).academy.baseUri, Uri.parse('https://my.afaqdemo.nscom.ir/'));
    });

    test('accepts JSON payloads (camelCase and snake_case)', () {
      final a = parser.parse('{"baseUrl":"https://my.afaqdemo.nscom.ir","name":"آفاق","id":"1327"}');
      final b = parser.parse('{"base_url":"https://my.afaqdemo.nscom.ir","academy_name":"آفاق","academy_code":"1327"}');
      for (final r in [a, b]) {
        expect(r, isA<AcademyQrValid>());
        expect((r as AcademyQrValid).academy.id, '1327');
        expect(r.academy.name, 'آفاق');
      }
    });

    test('rejects foreign domains, http, junk and empty', () {
      expect(parser.parse('https://evil.example.com/'), isA<AcademyQrInvalid>());
      expect(parser.parse('https://nscom.ir.evil.com/'), isA<AcademyQrInvalid>());
      expect(parser.parse('http://my.afaqdemo.nscom.ir/'), isA<AcademyQrInvalid>());
      expect(parser.parse('WIFI:S:guest;T:WPA;P:123;;'), isA<AcademyQrInvalid>());
      expect(parser.parse('{not json'), isA<AcademyQrInvalid>());
      expect(parser.parse(''), isA<AcademyQrInvalid>());
    });
  });

  group('Academy JSON', () {
    test('round-trips through persistence format', () {
      final original = Academy(
        id: '1327',
        name: 'آفاق',
        branchCode: '01',
        logoUrl: Uri.parse('https://cdn.nscom.ir/logo.png'),
        baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'),
      );
      final copy = Academy.tryParse(original.toJson())!;
      expect(copy.toJson(), original.toJson());
    });

    test('rejects records without a valid https baseUrl', () {
      expect(Academy.tryParse({'name': 'x'}), isNull);
      expect(Academy.tryParse({'baseUrl': 'http://a.nscom.ir'}), isNull);
    });
  });

  group('resolveStartupRoute', () {
    test('dedicated + portal address → portal', () {
      final target = PortalTarget(baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'), academyCode: '1327');
      final route = resolveStartupRoute(_dedicatedTenant, portal: PortalFound(target));
      expect((route as OpenPortal).target, same(target));
    });

    test('dedicated without a portal address → unavailable, with the reason', () {
      for (final reason in PortalNotFoundReason.values) {
        final route = resolveStartupRoute(_dedicatedTenant, portal: PortalNotFound(reason));
        expect((route as PortalUnavailable).reason, reason);
      }
    });

    test('public + cached academy → portal for that academy', () {
      final route = resolveStartupRoute(_publicTenant, cachedAcademy: _academy);
      expect(route, isA<OpenPortal>());
      expect((route as OpenPortal).target.baseUri, _academy.baseUri);
    });

    test('public + no cached academy → discovery', () {
      expect(resolveStartupRoute(_publicTenant), isA<OpenDiscovery>());
    });

    test('public + cached academy no longer on an allowed domain → discovery', () {
      final stale = Academy(id: 'x', name: 'x', baseUri: Uri.parse('https://old-host.example.com/'));
      expect(resolveStartupRoute(_publicTenant, cachedAcademy: stale), isA<OpenDiscovery>());
    });
  });

  test('mock lookup returns one, many and none', () async {
    const mock = MockAcademyLookupService();
    expect(await mock.lookup('0012345679'), hasLength(1));
    expect(await mock.lookup('0499370899'), hasLength(2));
    expect(await mock.lookup('1000000001'), isEmpty);
  });
}
