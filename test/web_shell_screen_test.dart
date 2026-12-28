import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/bridge/js_bridge.dart';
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
  applicationId: 'ir.unit.student',
  appName: 'واحد',
  appType: TenantAppType.student,
  appMode: AppMode.dedicated,
  tokenStorageKey: 'access_token',
  academyCode: '1327',
);

const _portal = 'https://my.unit.test';
const _paymentLink = 'lims://ir.unit.student/payment?status=success&tracking=TRX-1';

const _offline = 'اتصال اینترنت برقرار نیست';
const _serverDown = 'دسترسی به سرور ممکن نیست';
const _exitHint = 'برای خروج دوباره دکمه بازگشت را بزنید';
const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

void main() {
  late FakeWebViewPlatform platform;
  late FakeConnectivity connectivity;
  late FakeMessaging messaging;
  late PushService push;
  late StreamController<Uri> links;
  late PaymentLinkService payments;

  /// Links handed to other apps.
  late List<String> launched;
  late bool canLaunch;
  late int exits;

  FakeWebView web() => platform.webView;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    platform = FakeWebViewPlatform.install();
    connectivity = FakeConnectivity();
    messaging = FakeMessaging();
    push = PushService(messaging: messaging, rotationStore: FakeRotationStore());
    links = StreamController<Uri>.broadcast(sync: true);
    payments = PaymentLinkService(links.stream)
      ..start()
      ..bindTenant(_tenant.applicationId);

    launched = [];
    canLaunch = true;
    exits = 0;
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    // The loading animation never ends, so pumpAndSettle would wait forever.
    binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(binding.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_launcher, (call) async {
      if (!canLaunch) throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
      launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits++;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_launcher, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });

  Future<void> pumpShell(WidgetTester tester, {Future<bool> Function()? reopenIfPortalMoved}) async {
    await tester.pumpWidget(MaterialApp(
      home: WebShellScreen(
        tenant: _tenant,
        target: PortalTarget(baseUri: Uri.parse('$_portal/'), academyCode: '1327'),
        sessionStore: SessionStore(),
        connectivity: connectivity,
        pushService: push,
        paymentLinks: payments,
        appVersion: '3.0.0',
        reopenIfPortalMoved: reopenIfPortalMoved,
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> pressBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('opens the portal and hides the progress bar when it has loaded', (tester) async {
    await pumpShell(tester);
    expect(web().initialUrl, Uri.parse('$_portal/'));

    web().startLoad();
    web().progress(40);
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    web().progress(100);
    web().finishLoad();
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(platform.webViews, hasLength(1));
  });

  testWidgets('WebView settings that online classes and external links depend on', (tester) async {
    await pumpShell(tester);
    final settings = web().settings;
    expect(settings.javaScriptCanOpenWindowsAutomatically, isTrue);
    expect(settings.supportMultipleWindows, isNot(true));
    expect(settings.useShouldOverrideUrlLoading, isTrue);
    expect(settings.useOnDownloadStart, isTrue);
    expect(settings.allowFileAccess, isFalse);
    expect(settings.mixedContentMode, MixedContentMode.MIXED_CONTENT_NEVER_ALLOW);
  });

  group('empty page', () {
    /// Time for the next question to the page and for the cover to fade.
    Future<void> pumpAnswer(WidgetTester tester) async {
      await tester.pump(PageContentWatcher.interval);
      await tester.pumpAndSettle();
    }

    testWidgets('the loading animation covers the portal until it shows something', (tester) async {
      await pumpShell(tester);
      expect(find.byType(LimsLoading), findsOneWidget);

      web().startLoad();
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsOneWidget);

      // Before onLoadStop: that event also waits for the images of the page.
      web().hasContent = true;
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsNothing);
    });

    testWidgets('a new page is covered while it is empty, the page before it is not', (tester) async {
      await pumpShell(tester);
      web().load();
      await pumpAnswer(tester);

      web().startLoad('$_portal/dashboard');
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsNothing);

      web().hasContent = false;
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsOneWidget);

      web().finishLoad();
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsNothing);
    });

    testWidgets('a finished page without an answer is shown after a while', (tester) async {
      await pumpShell(tester);
      web().startLoad();
      web().finishLoad();
      web().hasContent = null;
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsOneWidget);

      await tester.pump(PageContentWatcher.limitAfterLoad);
      await tester.pumpAndSettle();
      expect(find.byType(LimsLoading), findsNothing);
    });

    testWidgets('a failed page shows the error, and its retry the animation again', (tester) async {
      await pumpShell(tester);
      web().startLoad();
      web().fail();
      await tester.pumpAndSettle();
      expect(find.text(_serverDown), findsOneWidget);
      expect(find.byType(LimsLoading), findsNothing);

      await tester.tap(find.text('تلاش مجدد'));
      await tester.pump();
      await tester.pump();
      // At once: a fade would show the error page of the WebView.
      final fade = find.ancestor(of: find.byType(LimsLoading), matching: find.byType(FadeTransition));
      expect(tester.widget<FadeTransition>(fade.first).opacity.value, 1);
    });

    testWidgets('a link that became a download leaves the open page uncovered', (tester) async {
      await pumpShell(tester);
      web().load();
      await pumpAnswer(tester);
      web().startLoad('$_portal/file.pdf');
      web().startDownload('$_portal/file.pdf');
      await tester.pumpAndSettle();
      expect(find.byType(LimsLoading), findsNothing);
    });

    testWidgets('a pull-to-refresh keeps its spinner instead', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/dashboard');
      web().navigateInPage('$_portal/dashboard');
      await pumpAnswer(tester);
      web().pullToRefresh.pull();
      await tester.pump();
      web().startLoad();
      web().hasContent = false;
      await pumpAnswer(tester);
      expect(find.byType(LimsLoading), findsNothing);
      web().finishLoad();
      await pumpAnswer(tester);
    });
  });

  group('network', () {
    testWidgets('a failed page is covered and retried on request', (tester) async {
      await pumpShell(tester);
      web().startLoad();
      web().fail();
      await tester.pump();
      expect(find.text(_serverDown), findsOneWidget);

      await tester.tap(find.text('تلاش مجدد'));
      await tester.pumpAndSettle();
      expect(web().calls, ['reload']);
      expect(find.text(_serverDown), findsNothing);
    });

    testWidgets('a failed image or script does not cover the page', (tester) async {
      await pumpShell(tester);
      web().load();
      web().fail(mainFrame: false);
      await tester.pump();
      expect(find.text(_serverDown), findsNothing);
    });

    testWidgets('retries by itself when the network is back', (tester) async {
      await pumpShell(tester);
      web().startLoad();
      connectivity.set(false);
      web().fail();
      await tester.pump();
      expect(find.text(_offline), findsOneWidget);
      expect(web().calls, isEmpty);

      connectivity.set(true);
      await tester.pumpAndSettle();
      expect(web().calls, ['reload']);
      expect(find.text(_offline), findsNothing);
    });

    testWidgets('a page loaded from the cache while offline is loaded again', (tester) async {
      connectivity.online = false;
      await pumpShell(tester);
      web().load();
      await tester.pump();
      expect(web().calls, isEmpty);

      connectivity.set(true);
      await tester.pumpAndSettle();
      expect(web().calls, ['reload']);
    });

    testWidgets('also when the network came back during that load', (tester) async {
      connectivity.online = false;
      await pumpShell(tester);
      web().startLoad();
      connectivity.set(true);
      await tester.pump();
      expect(web().calls, isEmpty);

      web().progress(100);
      web().finishLoad();
      await tester.pumpAndSettle();
      expect(web().calls, ['reload']);

      // The second load is a normal one: no endless reload.
      web().load();
      await tester.pumpAndSettle();
      expect(web().calls, ['reload']);
    });

    testWidgets('a short network loss does not reload the open page', (tester) async {
      await pumpShell(tester);
      web().load();
      connectivity.set(false);
      await tester.pump();
      expect(find.text(_offline), findsOneWidget);

      connectivity.set(true);
      await tester.pumpAndSettle();
      expect(find.text(_offline), findsNothing);
      expect(web().calls, isEmpty);
    });

    testWidgets('an error page outside the portal is replaced by the start page', (tester) async {
      await pumpShell(tester);
      web().startLoad('chrome-error://chromewebdata/');
      web().fail();
      await tester.pump();
      await tester.tap(find.text('تلاش مجدد'));
      await tester.pumpAndSettle();
      expect(web().calls, ['load $_portal/']);
    });

    testWidgets('retry first asks whether the portal has moved', (tester) async {
      final answer = Completer<bool>();
      var questions = 0;
      await pumpShell(tester, reopenIfPortalMoved: () {
        questions++;
        return answer.future;
      });
      web().startLoad();
      web().fail();
      await tester.pump();
      await tester.tap(find.text('تلاش مجدد'));
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);

      // The network event must not start a second retry.
      connectivity.set(true);
      await tester.pump();
      expect(questions, 1);
      expect(web().calls, isEmpty);

      answer.complete(false);
      await tester.pumpAndSettle();
      expect(web().calls, ['reload']);
    });
  });

  group('back', () {
    testWidgets('closes an open portal dialog and stays on the page', (tester) async {
      await pumpShell(tester);
      web()
        ..load()
        ..hasHistory = true
        ..closeDialog = () async => true;
      await pressBack(tester);
      expect(web().calls, isEmpty);
      expect(find.text(_exitHint), findsNothing);
    });

    testWidgets('goes back in the history when nothing is open', (tester) async {
      await pumpShell(tester);
      web()
        ..load()
        ..hasHistory = true;
      await pressBack(tester);
      expect(web().calls, ['back']);
      expect(exits, 0);
    });

    testWidgets('a second press while a dialog closes does not leave the page', (tester) async {
      await pumpShell(tester);
      final closed = Completer<bool>();
      var asked = 0;
      web()
        ..load()
        ..hasHistory = true
        // The page finds nothing more to close the second time.
        ..closeDialog = () => asked++ == 0 ? closed.future : Future.value(false);
      await pressBack(tester);
      await pressBack(tester);
      closed.complete(true);
      await tester.pumpAndSettle();
      expect(web().calls, isEmpty);
    });

    testWidgets('a page that does not answer does not block back', (tester) async {
      await pumpShell(tester);
      web()
        ..load()
        ..hasHistory = true
        ..closeDialog = () => Completer<Object?>().future;
      await pressBack(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(web().calls, ['back']);
    });

    testWidgets('on the first page two quick presses leave the app', (tester) async {
      await pumpShell(tester);
      web().load();
      await pressBack(tester);
      expect(find.text(_exitHint), findsOneWidget);
      expect(exits, 0);
      await pressBack(tester);
      expect(exits, 1);
    });

    testWidgets('does not walk the history behind the offline message', (tester) async {
      await pumpShell(tester);
      web()
        ..load()
        ..hasHistory = true;
      connectivity.set(false);
      await tester.pump();
      await pressBack(tester);
      expect(web().calls, isEmpty);
      expect(find.text(_exitHint), findsOneWidget);
    });
  });

  group('history after login and logout', () {
    testWidgets('login: cleared once, after the dashboard has loaded', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/login');
      expect(await web().callBridge('navigation.resetHistory'), isTrue);

      web().startLoad('$_portal/dashboard');
      web().navigateInPage('$_portal/dashboard');
      await tester.pump();
      expect(web().calls, isEmpty);

      web().finishLoad();
      await tester.pump();
      expect(web().calls, ['clearHistory']);

      web().navigateInPage('$_portal/my-class');
      await tester.pump();
      expect(web().calls, ['clearHistory']);
    });

    testWidgets('logout: cleared at once and again on the login page', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'session_token': 'secret'});
      await pumpShell(tester);
      web().load('$_portal/more');
      expect(await web().callBridge('auth.clearToken'), isTrue);
      expect(await SessionStore().readToken(), isNull);
      expect(web().calls, ['clearHistory']);

      web().navigateInPage('$_portal/login');
      await tester.pumpAndSettle();
      expect(web().calls, ['clearHistory', 'clearHistory']);
      expect(messaging.deletes, 1, reason: 'the next student must not get this one\'s notifications');
    });

    testWidgets('the bridge refuses a page that is not the portal', (tester) async {
      FlutterSecureStorage.setMockInitialValues({'session_token': 'secret'});
      await pumpShell(tester);
      web().load('https://evil.test/');
      expect(await web().callBridge('auth.getToken'), isNot('secret'));
    });
  });

  group('links', () {
    testWidgets('portal pages stay, other sites and schemes open in another app', (tester) async {
      await pumpShell(tester);
      web().load();
      expect(await web().openLink('$_portal/wallet'), NavigationActionPolicy.ALLOW);
      expect(launched, isEmpty);

      expect(await web().openLink('https://class.test/join?id=1'), NavigationActionPolicy.CANCEL);
      expect(await web().openLink('tel:02112345678'), NavigationActionPolicy.CANCEL);
      expect(await web().openLink('https://my.unit.test.evil.test/'), NavigationActionPolicy.CANCEL);
      expect(launched, ['https://class.test/join?id=1', 'tel:02112345678', 'https://my.unit.test.evil.test/']);
    });

    testWidgets('a frame of another site loads inside the page', (tester) async {
      await pumpShell(tester);
      web().load();
      expect(await web().openLink('https://video.test/embed', mainFrame: false), NavigationActionPolicy.ALLOW);
      expect(launched, isEmpty);
    });

    testWidgets('a link no app can open keeps the portal and says so', (tester) async {
      canLaunch = false;
      await pumpShell(tester);
      web().load();
      expect(await web().openLink('mailto:a@unit.test'), NavigationActionPolicy.CANCEL);
      await tester.pump();
      expect(find.text('برنامه‌ای برای باز کردن این لینک پیدا نشد.'), findsOneWidget);
      expect(find.text(_serverDown), findsNothing);
    });
  });

  group('payment result', () {
    Iterable<String> delivered() => web().scripts.where((s) => s.contains(JsBridge.paymentEventName));

    testWidgets('waits for the page and is delivered once', (tester) async {
      await pumpShell(tester);
      web().load();
      // The page that is still visible is going away.
      web().startLoad('$_portal/dashboard');
      links.add(Uri.parse(_paymentLink));
      await tester.pump();
      expect(delivered(), isEmpty);

      web().finishLoad();
      await tester.pump();
      expect(delivered().single, contains('TRX-1'));

      web().load();
      await tester.pump();
      expect(delivered(), hasLength(1));
    });

    testWidgets('is delivered after a link that became a download', (tester) async {
      await pumpShell(tester);
      web().load();
      // An old WebView (69) reports the start of this navigation, but never its end.
      web().startLoad();
      links.add(Uri.parse(_paymentLink));
      await tester.pump();
      expect(delivered(), isEmpty);

      web().startDownload('$_portal/file.pdf');
      await tester.pump();
      expect(delivered().single, contains('TRX-1'));
    });

    testWidgets('never reaches a page of another site', (tester) async {
      await pumpShell(tester);
      web().load('https://evil.test/');
      links.add(Uri.parse(_paymentLink));
      await tester.pump();
      expect(delivered(), isEmpty);
      expect(payments.pending.value, isNotNull);
    });
  });

  group('notifications', () {
    testWidgets('one that started the app decides the first page', (tester) async {
      push.pendingOpen.value = Uri.parse('$_portal/notification');
      await pumpShell(tester);
      expect(web().initialUrl.path, '/notification');
      expect(web().calls, isEmpty);
      expect(push.pendingOpen.value, isNull);
    });

    testWidgets('tapped later: portal pages open here, others in the browser', (tester) async {
      await pumpShell(tester);
      web().load();
      push.pendingOpen.value = Uri.parse('$_portal/quiz');
      await tester.pump();
      expect(web().calls, ['load $_portal/quiz']);

      push.pendingOpen.value = Uri.parse('https://news.test/');
      await tester.pump();
      expect(web().calls, hasLength(1));
      expect(launched, ['https://news.test/']);
    });

    testWidgets('the portal is told about a new push token, without the token', (tester) async {
      await pumpShell(tester);
      web().load();
      push.token.value = 'fcm-secret';
      await tester.pump();
      expect(web().scripts, [JsBridge.pushTokenEventScript]);
    });
  });

  group('pull to refresh', () {
    testWidgets('only on pages that show data', (tester) async {
      await pumpShell(tester);
      web().navigateInPage('$_portal/dashboard');
      expect(web().pullToRefresh.enabled, isTrue);
      web().navigateInPage('$_portal/profile');
      expect(web().pullToRefresh.enabled, isFalse);
    });

    testWidgets('reloads and stops the spinner when the page has loaded', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/dashboard');
      web().pullToRefresh.pull();
      await tester.pump();
      expect(web().calls, ['reload']);
      expect(web().pullToRefresh.ended, 0);

      web().load();
      await tester.pump();
      expect(web().pullToRefresh.ended, 1);
    });

    testWidgets('the spinner stops when the server does not answer', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/dashboard');
      web().pullToRefresh.pull();
      await tester.pump();
      await tester.pump(const Duration(seconds: 15));
      expect(web().pullToRefresh.ended, 1);
    });

    testWidgets('a pull on a page with typed data does not reload it', (tester) async {
      await pumpShell(tester);
      web().load('$_portal/survey');
      web().pullToRefresh.pull();
      await tester.pump();
      expect(web().calls, isEmpty);
      expect(web().pullToRefresh.ended, 1);
    });
  });
}
