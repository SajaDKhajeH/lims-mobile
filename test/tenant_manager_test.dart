import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/core/tenant/tenant_manager.dart';

Map<String, dynamic> _dedicated() => {
      'tenantId': 'ir.nscom.afaqdemo.student',
      'applicationId': 'ir.nscom.afaqdemo.student',
      'appName': 'لیمس',
      'appType': 'student',
      'academyCode': '1327',
      'web': {
        'allowedHosts': ['CDN.example.ir'],
      },
    };

Map<String, dynamic> _public() => {
      'tenantId': 'ir.nscom.lims.student',
      'applicationId': 'ir.nscom.lims.student',
      'appName': 'لیمس',
      'appType': 'student',
      'appMode': 'public',
      'public': {
        'allowedDomains': ['nscom.ir'],
        'lookupUrl': 'https://api.nscom.ir/academies/lookup',
      },
    };

void main() {
  group('dedicated', () {
    test('parses with defaults and the academy, without any portal address', () {
      final config = TenantManager.parse(jsonEncode(_dedicated()));

      expect(config.appMode, AppMode.dedicated);
      expect(config.isPublic, isFalse);
      expect(config.tokenStorageKey, 'access_token');
      expect(config.publicConfig, isNull);
      expect(config.academyCode, '1327');
      expect(config.extraHosts, {'CDN.example.ir'});
    });

    test('target host allow-list requires https and a listed host', () {
      final target = PortalTarget(
        baseUri: Uri.parse('https://my.afaqdemo.nscom.ir/'),
        academyCode: '1327',
        extraHosts: {'CDN.example.ir'},
      );

      expect(target.isAllowedHost(Uri.parse('https://my.afaqdemo.nscom.ir/x')), isTrue);
      expect(target.isAllowedHost(Uri.parse('http://my.afaqdemo.nscom.ir/x')), isFalse);
      expect(target.isAllowedHost(Uri.parse('https://cdn.example.ir/a.js')), isTrue);
      expect(target.isAllowedHost(Uri.parse('https://evil.example.com')), isFalse);
    });

    test('web is optional', () {
      final json = _dedicated()..remove('web');
      expect(TenantManager.parse(jsonEncode(json)).extraHosts, isEmpty);
    });

    test('requires a numeric academyCode', () {
      for (final code in [null, '', '0', 'TODO', '13 27', '-1']) {
        final json = _dedicated()..['academyCode'] = code;
        expect(() => TenantManager.parse(jsonEncode(json)), throwsA(isA<TenantConfigException>()), reason: '$code');
      }
    });
  });

  group('public', () {
    test('parses public section, no academy', () {
      final config = TenantManager.parse(jsonEncode(_public()));

      expect(config.isPublic, isTrue);
      expect(config.academyCode, isNull);
      expect(config.publicConfig!.lookupUri, Uri.parse('https://api.nscom.ir/academies/lookup'));
    });

    test('domain allow-list matches the domain and its subdomains only', () {
      final public = TenantManager.parse(jsonEncode(_public())).publicConfig!;

      expect(public.isAllowedAcademyUri(Uri.parse('https://my.afaqdemo.nscom.ir/')), isTrue);
      expect(public.isAllowedAcademyUri(Uri.parse('https://nscom.ir/')), isTrue);
      expect(public.isAllowedAcademyUri(Uri.parse('https://evilnscom.ir/')), isFalse);
      expect(public.isAllowedAcademyUri(Uri.parse('https://nscom.ir.evil.com/')), isFalse);
      expect(public.isAllowedAcademyUri(Uri.parse('http://my.afaqdemo.nscom.ir/')), isFalse);
    });

    test('lookupUrl is optional', () {
      final json = _public()..['public'] = {'allowedDomains': ['nscom.ir']};
      expect(TenantManager.parse(jsonEncode(json)).publicConfig!.lookupUri, isNull);
    });

    test('requires allowedDomains', () {
      final json = _public()..['public'] = {'allowedDomains': <String>[]};
      expect(() => TenantManager.parse(jsonEncode(json)), throwsA(isA<TenantConfigException>()));
    });
  });

  test('rejects unknown appMode', () {
    final json = _dedicated()..['appMode'] = 'hybrid';
    expect(() => TenantManager.parse(jsonEncode(json)), throwsA(isA<TenantConfigException>()));
  });

  test('parses branding color override', () {
    final json = _dedicated()..['branding'] = {'primaryColor': '#123456'};
    expect(TenantManager.parse(jsonEncode(json)).primaryColorOverride?.toARGB32(), 0xFF123456);
  });

  test('bundled dev config and every registered tenant parse', () {
    final files = [
      File(TenantManager.assetPath),
      ...Directory('tenants')
          .listSync()
          .whereType<Directory>()
          .where((d) => !d.uri.pathSegments.reversed.elementAt(1).startsWith('_'))
          .map((d) => File('${d.path}/tenant_config.json')),
    ];
    for (final file in files) {
      expect(() => TenantManager.parse(file.readAsStringSync()), returnsNormally, reason: file.path);
    }
  });
}
