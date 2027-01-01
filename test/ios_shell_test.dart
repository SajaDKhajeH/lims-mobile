import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/payment/payment_link_service.dart';
import 'package:student_shell/core/push/push_service.dart';
import 'package:student_shell/core/storage/session_store.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/ui/shell/page_content_watcher.dart';
import 'package:student_shell/ui/shell/web_shell_screen.dart';
import 'package:student_shell/ui/widgets/lims_loading.dart';

import 'support/fake_web_view.dart';
import 'support/fakes.dart';

const _tenant = TenantConfig(
  tenantId: 'ir.unit.student',
  applicationId: 'ir.unit.student.ios',
  appName: 'واحد',
  appType: TenantAppType.student,
  appMode: AppMode.dedicated,
  tokenStorageKey: 'access_token',
  academyCode: '1327',
);

const _portal = 'https://my.unit.test';
const _serverDown = 'دسترسی به سرور ممکن نیست';
const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

final _onIos = TargetPlatformVariant.only(TargetPlatform.iOS);

/// Where the shell must treat WKWebView differently. The events follow the source
/// of flutter_inappwebview_ios 1.1.2; the real WebView is tested on a simulator.
void main() {
  late FakeWebViewPlatform platform;
  late PushService push;
  late List<String> launched;

  FakeWebView web() => platform.webView;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'session_token': 'secret'});
    platform = FakeWebViewPlatform.install();
    push = PushService(messaging: FakeMessaging(), rotationStore: FakeRotationStore());
    launched = [];
    reduceMotion();
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_launcher, (call) async {
      launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_launcher, null));
  });

  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: WebShellScreen(
        tenant: _tenant,
        target: PortalTarget(baseUri: Uri.parse('$_portal/'), academyCode: '1327'),
        sessionStore: SessionStore(),
        connectivity: FakeConnectivity(),
        pushService: push,
        paymentLinks: PaymentLinkService(const Stream.empty()),
        appVersion: '3.0.0',
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a valid certificate is left to the system, not refused', (tester) async {
    await pumpShell(tester);
    expect(await web().askServerTrust('my.unit.test'), isNull);
  }, variant: _onIos);

  testWidgets('Android still refuses an untrusted certificate', (tester) async {
    await pumpShell(tester);
    expect((await web().askServerTrust('my.unit.test'))?.action, ServerTrustAuthResponseAction.CANCEL);
  });

  testWidgets('a load that was stopped on purpose is not an unreachable server', (tester) async {
    await pumpShell(tester);
    web().load();
    for (final error in [
      WebResourceError(type: WebResourceErrorType.CANCELLED, description: 'cancelled'),
      WebResourceError(
        type: WebResourceErrorType.UNKNOWN,
        description: 'domain=WebKitErrorDomain, code=102, Frame load interrupted',
      ),
    ]) {
      web().fail(error: error);
      await tester.pump();
      expect(find.text(_serverDown), findsNothing, reason: error.description);
    }

    web().fail(error: WebResourceError(type: WebResourceErrorType.CANNOT_CONNECT_TO_HOST, description: 'refused'));
    await tester.pump();
    expect(find.text(_serverDown), findsOneWidget);
  }, variant: _onIos);

  group('window.open', () {
    testWidgets('another site opens in another app, not in the portal', (tester) async {
      await pumpShell(tester);
      web().load();
      expect(await web().openWindowOnIos('https://class.test/join?id=1'), NavigationActionPolicy.CANCEL);
      expect(launched, ['https://class.test/join?id=1']);
      expect(web().calls, isEmpty);
    }, variant: _onIos);

    testWidgets('a portal page opens in the same WebView', (tester) async {
      await pumpShell(tester);
      web().load();
      expect(await web().openWindowOnIos('$_portal/wallet'), NavigationActionPolicy.CANCEL);
      expect(web().calls, ['load $_portal/wallet']);
      expect(launched, isEmpty);
    }, variant: _onIos);

    testWidgets('frames and ordinary links are as on Android', (tester) async {
      await pumpShell(tester);
      web().load();
      expect(await web().openLink('https://video.test/embed', mainFrame: false), NavigationActionPolicy.ALLOW);
      expect(await web().openLink('$_portal/wallet'), NavigationActionPolicy.ALLOW);
      expect(await web().openLink('https://class.test/'), NavigationActionPolicy.CANCEL);
    }, variant: _onIos);
  });

  group('logout replaces the WebView, because iOS cannot clear its history', () {
    testWidgets('when the login page has loaded', (tester) async {
      await pumpShell(tester);
      expect(web().bootstrapScript, contains('"secret"'));
      web().load('$_portal/more');
      expect(await web().callBridge('auth.clearToken'), isTrue);
      web().startLoad('$_portal/login');
      await tester.pump(const Duration(seconds: 3));
      expect(platform.webViews, hasLength(1), reason: 'the login page is still loading');

      web().finishLoad();
      await tester.pumpAndSettle();
      expect(platform.webViews, hasLength(2));
      expect(web().initialUrl, Uri.parse('$_portal/'));
      expect(web().bootstrapScript, isNot(contains('secret')));

      // Only once, and the new page is a normal one.
      web().load('$_portal/login');
      await tester.pumpAndSettle();
      expect(platform.webViews, hasLength(2));
      expect(await web().openLink('https://class.test/'), NavigationActionPolicy.CANCEL);
    }, variant: _onIos);

    testWidgets('after a moment when no page loads', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/login');
      await web().callBridge('auth.clearToken');
      await tester.pump(const Duration(seconds: 1));
      expect(platform.webViews, hasLength(1));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(platform.webViews, hasLength(2));
    }, variant: _onIos);

    testWidgets('the new WebView is covered until it shows the login page', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/more');
      await tester.pump(PageContentWatcher.interval);
      await tester.pumpAndSettle();
      expect(find.byType(LimsLoading), findsNothing);

      await web().callBridge('auth.clearToken');
      web().load('$_portal/login');
      await tester.pumpAndSettle();
      expect(platform.webViews, hasLength(2));
      expect(find.byType(LimsLoading), findsOneWidget);
      // The old page's own time limit must not uncover the new, empty one.
      await tester.pump(PageContentWatcher.limitAfterLoad);
      await tester.pumpAndSettle();
      expect(find.byType(LimsLoading), findsOneWidget);

      web().load('$_portal/login');
      await tester.pump(PageContentWatcher.interval);
      await tester.pumpAndSettle();
      expect(find.byType(LimsLoading), findsNothing);
    }, variant: _onIos);

    testWidgets('a login keeps the WebView', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/login');
      await web().callBridge('navigation.resetHistory');
      web().load('$_portal/dashboard');
      await tester.pumpAndSettle();
      expect(platform.webViews, hasLength(1));
      expect(web().calls, isEmpty);
    }, variant: _onIos);
  });
}
