import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:student_shell/bridge/web_media_permissions.dart';
import 'package:student_shell/core/firebase/firebase_bootstrap.dart';
import 'package:student_shell/core/payment/payment_deep_link.dart';
import 'package:student_shell/core/push/push_messaging.dart';
import 'package:student_shell/core/push/push_service.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/core/tenant/tenant_manager.dart';
import 'package:student_shell/core/update/app_update.dart';
import 'package:student_shell/core/update/update_launcher.dart';
import 'package:student_shell/core/update/version_check_service.dart';
import 'package:student_shell/core/webview/webview_support.dart';

import 'support/fakes.dart';

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  void onAndroid(void Function() body) {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    body();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  }

  group('app id', () {
    String config({Object? ios}) => jsonEncode({
          'tenantId': 'ir.unit.student',
          'applicationId': 'ir.unit.student',
          'appName': 'واحد',
          'appType': 'student',
          'academyCode': '1327',
          'ios': ?ios,
        });

    test('is the bundle id on iOS and the applicationId on Android', () {
      final raw = config(ios: {'bundleId': 'ir.unit.student.ios'});
      expect(TenantManager.parse(raw).applicationId, 'ir.unit.student.ios');
      onAndroid(() => expect(TenantManager.parse(raw).applicationId, 'ir.unit.student'));
    });

    test('an app without a bundle id does not start as another app', () {
      for (final ios in [null, <String, Object>{}, {'bundleId': ' '}]) {
        expect(() => TenantManager.parse(config(ios: ios)), throwsA(isA<TenantConfigException>()));
      }
      onAndroid(() => expect(TenantManager.parse(config()).applicationId, 'ir.unit.student'));
    });

    test('every bundle id in tenants/ is accepted by the portal and used once', () {
      // `isValidAppPackage` of the portal: no hyphen, or the login and the payment return fail.
      final portalPattern = RegExp(r'^[A-Za-z]\w*(\.[A-Za-z]\w*)+$');
      final ids = <String>[];
      for (final folder in Directory('tenants').listSync().whereType<Directory>()) {
        final file = File('${folder.path}/tenant_config.json');
        if (!file.existsSync()) continue;
        final ios = (jsonDecode(file.readAsStringSync()) as Map)['ios'] as Map?;
        if (ios != null) ids.add(ios['bundleId'] as String);
      }
      expect(ids, isNotEmpty);
      expect(ids.where((id) => !portalPattern.hasMatch(id)), isEmpty);
      // Apple compares bundle ids without case.
      expect(ids.map((id) => id.toLowerCase()).toSet(), hasLength(ids.length));
    });
  });

  test('the version check asks for the iOS app', () {
    HttpVersionCheckService service() => HttpVersionCheckService(
          apiBaseUri: Uri.parse('https://api.unit.test/student'),
          appPackage: 'ir.unit.student.ios',
          currentBuildNumber: 7,
        );
    expect(service().requestUri.queryParameters['platform'], 'Ios');
    onAndroid(() => expect(service().requestUri.queryParameters['platform'], 'Android'));
  });

  test('an update opens only its own download link, never Cafe Bazaar', () {
    AppUpdate update(String? url) => AppUpdate(
          latestVersion: '3.0.2',
          latestBuildNumber: 302,
          isForce: true,
          notes: const [],
          downloadUri: url == null ? null : Uri.parse(url),
        );
    expect(UpdateLauncher.candidates(update('https://apps.unit.test/a'), 'ir.unit.student.ios').map((u) => '$u'),
        ['https://apps.unit.test/a']);
    expect(UpdateLauncher.candidates(update(null), 'ir.unit.student.ios'), isEmpty);
  });

  test('the WebView of iOS is never called outdated', () async {
    final support = WebViewSupport(
      userAgent: () async => fail('iOS needs no check'),
      packageName: () async => fail('iOS has no WebView package'),
    );
    expect(await support.findOutdated(), isNull);
  });

  group('Firebase', () {
    const names = [
      'FIREBASE_API_KEY',
      'FIREBASE_APP_ID',
      'FIREBASE_MESSAGING_SENDER_ID',
      'FIREBASE_PROJECT_ID',
      'FIREBASE_STORAGE_BUCKET',
    ];
    final missing = {for (final name in names) name: ''};
    Map<String, String> values(String platform) => {
          for (final name in names) name: 'unit',
          'FIREBASE_APP_ID': '1:123456:$platform:abcdef',
          'FIREBASE_MESSAGING_SENDER_ID': '123456',
        };

    test('may be missing on iOS only', () {
      expect(FirebaseBootstrap.isConfiguredIn(missing), isFalse);
      onAndroid(() => expect(FirebaseBootstrap.isConfiguredIn(missing), isTrue));
    });

    test('incomplete options still fail', () {
      final partly = {...missing, 'FIREBASE_API_KEY': 'unit'};
      expect(FirebaseBootstrap.isConfiguredIn(partly), isTrue);
      expect(() => FirebaseBootstrap.optionsFromValues(partly), throwsStateError);
    });

    test('the app id must belong to the platform', () {
      expect(FirebaseBootstrap.optionsFromValues(values('ios')).appId, contains(':ios:'));
      expect(() => FirebaseBootstrap.optionsFromValues(values('android')), throwsStateError);
      onAndroid(() => expect(() => FirebaseBootstrap.optionsFromValues(values('ios')), throwsStateError));
    });

    test('without it the portal gets no token, and a logout still works', () async {
      final push = PushService(messaging: const NoPushMessaging(), rotationStore: FakeRotationStore());
      expect(await push.requestToken(), isNull);
      await push.rotateToken();
      expect(push.token.value, isNull);
    });
  });

  group('payment link', () {
    const id = 'ir.Unit.student.ios';
    const guid = '0f8fad5b-d9cb-469f-a165-70867728950e';
    PaymentResult? parse(String link) => PaymentDeepLink.parse(Uri.parse(link), applicationId: id);

    test('is accepted with the shared scheme and with the bundle id as scheme', () {
      for (final start in ['lims://ir.unit.student.ios/payment', 'ir.unit.student.ios://payment', 'ir.unit.student.ios://payment/']) {
        final result = parse('$start?status=success&tracking=T-1&session=$guid');
        expect(result?.status, 'success', reason: start);
        expect(result?.trackingCode, 'T-1');
      }
    });

    test('of another app or place is refused', () {
      for (final link in [
        'lims://ir.other.student.ios/payment?status=success',
        'ir.other.student.ios://payment?status=success',
        'ir.unit.student.ios://other?status=success',
        'ir.unit.student.ios://payment/x?status=success',
        'https://payment?status=success',
      ]) {
        expect(parse(link), isNull, reason: link);
      }
    });

    test('the own scheme is iOS only', () {
      onAndroid(() => expect(parse('ir.unit.student.ios://payment?status=success'), isNull));
    });
  });

  group('camera and microphone together (video)', () {
    final target = PortalTarget(baseUri: Uri.parse('https://my.unit.test/'), academyCode: '1327');
    Future<PermissionResponseAction?> ask({required bool camera}) async {
      final permissions = WebMediaPermissions(
        target: target,
        requester: (permission) async => permission == Permission.microphone || camera
            ? RuntimePermissionResult.granted
            : RuntimePermissionResult.denied,
      );
      final response = await permissions.handle(PermissionRequest(
        origin: WebUri('https://my.unit.test'),
        resources: [PermissionResourceType.CAMERA_AND_MICROPHONE],
      ));
      return response.action;
    }

    test('need both permissions, because iOS cannot grant one of them', () async {
      expect(await ask(camera: true), PermissionResponseAction.GRANT);
      expect(await ask(camera: false), PermissionResponseAction.DENY);
    });
  });
}
