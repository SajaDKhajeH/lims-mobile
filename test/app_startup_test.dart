import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/app.dart';
import 'package:student_shell/core/academy/academy.dart';
import 'package:student_shell/core/academy/academy_lookup_service.dart';
import 'package:student_shell/core/academy/academy_store.dart';
import 'package:student_shell/core/academy/qr_academy_resolver.dart';
import 'package:student_shell/core/payment/payment_link_service.dart';
import 'package:student_shell/core/portal/portal_resolver.dart';
import 'package:student_shell/core/portal/portal_url_service.dart';
import 'package:student_shell/core/push/push_service.dart';
import 'package:student_shell/core/startup/app_startup.dart';
import 'package:student_shell/core/storage/session_store.dart';
import 'package:student_shell/core/tenant/tenant_manager.dart';
import 'package:student_shell/core/update/app_update.dart';
import 'package:student_shell/core/update/update_launcher.dart';
import 'package:student_shell/core/update/update_prompt_store.dart';
import 'package:student_shell/core/update/version_check_service.dart';
import 'package:student_shell/core/webview/webview_support.dart';
import 'package:student_shell/ui/discovery/academy_discovery_screen.dart';
import 'package:student_shell/ui/shell/outdated_webview_screen.dart';
import 'package:student_shell/ui/shell/portal_unavailable_screen.dart';
import 'package:student_shell/ui/shell/web_shell_screen.dart';
import 'package:student_shell/ui/splash/splash_screen.dart';
import 'package:student_shell/ui/update/force_update_screen.dart';

import 'support/fake_web_view.dart';
import 'support/fakes.dart';

const _package = 'ir.unit.student';
const _dedicated = {
  'tenantId': _package,
  'applicationId': _package,
  'appName': 'واحد',
  'appType': 'student',
  'appMode': 'dedicated',
  'academyCode': '1327',
  'bridge': {'tokenStorageKey': 'access_token'},
};
final _public = {
  ..._dedicated,
  'appMode': 'public',
  'public': {
    'allowedDomains': ['unit.test'],
  },
  'ios': {'bundleId': _package},
}..remove('academyCode');

final _old = Uri.parse('https://my.old.test/');
final _new = Uri.parse('https://my.new.test/');
final _academy = Academy(id: '7', name: 'آموزشگاه', baseUri: Uri.parse('https://seven.unit.test/'));

const _forced = AppUpdate(latestVersion: '3.0.2', latestBuildNumber: 302, isForce: true);
const _optional = AppUpdate(latestVersion: '3.0.3', latestBuildNumber: 303, isForce: false);

String _userAgent(int chrome) =>
    'Mozilla/5.0 (Linux; Android 9; wv) AppleWebKit/537.36 Version/4.0 Chrome/$chrome.0.3497.100 Mobile Safari/537.36';

class _PortalServer implements PortalUrlService {
  Future<Uri?> Function() answer = () async => _old;
  int calls = 0;

  @override
  Future<Uri?> fetch(String academyCode) {
    calls++;
    return answer();
  }
}

class _AcademyLookup implements AcademyLookupService {
  List<Academy> answer = const [];
  final asked = <String>[];

  @override
  Future<List<Academy>> lookup(String nationalCode) async {
    asked.add(nationalCode);
    return answer;
  }
}

class _VersionCheck implements VersionCheckService {
  _VersionCheck(this._check);
  final Future<AppUpdate?> Function() _check;

  @override
  Future<AppUpdate?> check() => _check();
}

void main() {
  late Map<String, Object> config;
  late FakeWebViewPlatform platform;
  late FakeConnectivity connectivity;
  late FakeMessaging messaging;
  late PushService push;
  late _PortalServer server;
  late FakePortalUrlStore store;
  late StreamController<Uri> links;
  late PaymentLinkService payments;
  late List<Uri> storeLinks;
  late _AcademyLookup academies;
  VersionCheckService? versionCheck;
  late Future<String> Function() userAgent;

  setUp(() {
    config = _dedicated;
    FlutterSecureStorage.setMockInitialValues({});
    platform = FakeWebViewPlatform.install();
    connectivity = FakeConnectivity();
    messaging = FakeMessaging();
    push = PushService(messaging: messaging, rotationStore: FakeRotationStore());
    server = _PortalServer();
    store = FakePortalUrlStore();
    links = StreamController<Uri>.broadcast(sync: true);
    payments = PaymentLinkService(links.stream)..start();
    storeLinks = [];
    academies = _AcademyLookup();
    versionCheck = null;
    userAgent = () async => _userAgent(138);

    // The tenant of this test instead of the one that is staged in assets/.
    rootBundle.clear();
    final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = utf8.decode(message!.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes));
      return key == TenantManager.assetPath ? ByteData.sublistView(utf8.encode(jsonEncode(config))) : null;
    });
    addTearDown(() {
      messenger.setMockMessageHandler('flutter/assets', null);
      rootBundle.clear();
    });
  });

  PortalResolver resolver() => PortalResolver(service: server, store: store);

  WebViewSupport webViewSupport() =>
      WebViewSupport(userAgent: () => userAgent(), packageName: () async => 'com.android.chrome');

  AppStartup startup() => AppStartup(
        connectivity: connectivity,
        academyStore: AcademyStore(),
        pushService: push,
        portalResolver: resolver(),
        webViewSupport: webViewSupport(),
        versionCheckFor: (_) => versionCheck,
      );

  group('AppStartup', () {
    /// Runs the startup and returns the result with the time the splash took.
    Future<(StartupResult, Duration)> run(WidgetTester tester) async {
      StartupResult? result;
      unawaited(startup().run().then((value) => result = value));
      var elapsed = Duration.zero;
      const step = Duration(milliseconds: 100);
      while (result == null && elapsed < const Duration(seconds: 30)) {
        await tester.pump(step);
        elapsed += step;
      }
      return (result!, elapsed);
    }

    testWidgets('a quick start still shows the splash for its minimum time', (tester) async {
      final (result, elapsed) = await run(tester);
      expect((result.route as OpenPortal).target.baseUri, _old);
      expect(result.update, isNull);
      expect(elapsed, greaterThanOrEqualTo(AppStartup.minimumSplash));
      expect(elapsed, lessThan(const Duration(seconds: 2)));
    });

    testWidgets('services that never answer do not hold the app', (tester) async {
      store.value = _old;
      server.answer = () => Completer<Uri?>().future;
      messaging.permissionGate = Completer();
      versionCheck = _VersionCheck(() => Completer<AppUpdate?>().future);
      userAgent = () => Completer<String>().future;

      final (result, elapsed) = await run(tester);
      expect((result.route as OpenPortal).target.baseUri, _old);
      expect(result.update, isNull);
      expect(result.lateUpdate, isNotNull);
      // They wait side by side, not one after the other.
      expect(elapsed, lessThanOrEqualTo(const Duration(milliseconds: 3200)));
    });

    testWidgets('an answer that comes while the splash still waits for the portal counts', (tester) async {
      server.answer = () => Future.delayed(const Duration(seconds: 6), () => _old);
      versionCheck = _VersionCheck(() => Future.delayed(const Duration(seconds: 5), () => _forced));
      final (result, _) = await run(tester);
      expect(result.update, same(_forced));
      expect(result.lateUpdate, isNull);
    });

    testWidgets('a failed version check opens the app', (tester) async {
      versionCheck = _VersionCheck(() async => throw Exception('HTTP 500'));
      final (result, _) = await run(tester);
      expect(result.route, isA<OpenPortal>());
      expect(result.update, isNull);
    });

    testWidgets('first start without an answer: no portal, after the longer wait', (tester) async {
      server.answer = () => Completer<Uri?>().future;
      final (result, elapsed) = await run(tester);
      expect((result.route as PortalUnavailable).reason, PortalNotFoundReason.unreachable);
      expect(elapsed, greaterThanOrEqualTo(const Duration(seconds: 10)));
    });

    testWidgets('the public app uses the saved academy and asks for no portal address', (tester) async {
      config = _public;
      await AcademyStore().save(_academy);
      final (result, _) = await run(tester);
      expect((result.route as OpenPortal).academy!.id, '7');
      expect(server.calls, 0);
    });
  });

  group('StudentShellApp', () {
    Future<void> pumpApp(WidgetTester tester) async {
      await tester.pumpWidget(StudentShellApp(
        sessionStore: SessionStore(),
        academyStore: AcademyStore(),
        connectivity: connectivity,
        pushService: push,
        portalResolver: resolver(),
        paymentLinks: payments,
        appVersion: '3.0.0',
        updatePromptStore: SecureUpdatePromptStore(),
        updateLauncher: UpdateLauncher(launch: (uri) async {
          storeLinks.add(uri);
          return true;
        }),
        webViewSupport: webViewSupport(),
        qrAcademyResolver: QrAcademyResolver(server),
        academyLookup: academies,
        versionCheckFor: (_) => versionCheck,
      ));
      expect(find.byType(SplashScreen), findsOneWidget);
      // Not pumpAndSettle: the splash and the progress bar never settle.
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('dedicated app opens its portal', (tester) async {
      await pumpApp(tester);
      expect(find.byType(WebShellScreen), findsOneWidget);
      expect(find.byType(SplashScreen), findsNothing);
      expect(platform.webView.initialUrl, _old);
      expect(store.value, _old);
    });

    testWidgets('without an address it waits, then opens the portal', (tester) async {
      server.answer = () async => throw const PortalUrlException('timeout');
      await pumpApp(tester);
      expect(find.byType(PortalUnavailableScreen), findsOneWidget);
      expect(platform.webViews, isEmpty);

      server.answer = () async => _new;
      await tester.tap(find.text('تلاش مجدد'));
      await settle(tester);
      expect(platform.webView.initialUrl, _new);
    });

    testWidgets('the academy moved: retry opens the new address in a new WebView', (tester) async {
      await pumpApp(tester);
      server.answer = () async => _new;
      platform.webView
        ..startLoad()
        ..fail();
      await tester.pump();
      await tester.tap(find.text('تلاش مجدد'));
      await settle(tester);

      expect(platform.webViews, hasLength(2));
      expect(platform.webView.initialUrl, _new);
      expect(platform.webViews.first.calls, isEmpty);
      expect(find.byType(WebShellScreen), findsOneWidget);
      expect(store.value, _new);
    });

    testWidgets('the address is the same: retry reloads the page', (tester) async {
      await pumpApp(tester);
      platform.webView
        ..startLoad()
        ..fail();
      await tester.pump();
      await tester.tap(find.text('تلاش مجدد'));
      await settle(tester);
      expect(platform.webViews, hasLength(1));
      expect(platform.webView.calls, ['reload']);
      expect(server.calls, 2);
    });

    testWidgets('a WebView that cannot run the portal: a message instead of a white page', (tester) async {
      userAgent = () async => _userAgent(69);
      await pumpApp(tester);
      expect(find.byType(OutdatedWebViewScreen), findsOneWidget);
      expect(platform.webViews, isEmpty);

      userAgent = () async => _userAgent(138);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(platform.webView.initialUrl, _old);
    });

    testWidgets('a forced update locks the app until the server releases it', (tester) async {
      AppUpdate? answer = _forced;
      versionCheck = _VersionCheck(() async => answer);
      await pumpApp(tester);
      expect(find.byType(ForceUpdateScreen), findsOneWidget);
      expect(platform.webViews, isEmpty);

      answer = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.byType(ForceUpdateScreen), findsNothing);
      expect(platform.webView.initialUrl, _old);
    });

    testWidgets('a payment link that started the app is not held up by a forced update', (tester) async {
      versionCheck = _VersionCheck(() async => _forced);
      links.add(Uri.parse('lims://$_package/payment?status=success&tracking=TRX-1'));
      await pumpApp(tester);
      expect(find.byType(ForceUpdateScreen), findsNothing);

      platform.webView.load();
      await tester.pump();
      expect(platform.webView.scripts.single, contains('TRX-1'));
    });

    testWidgets('an optional update is offered over the portal, once per release', (tester) async {
      versionCheck = _VersionCheck(() async => _optional);
      await pumpApp(tester);
      await settle(tester);
      expect(platform.webViews, hasLength(1));
      await tester.tap(find.text('بعداً'));
      await settle(tester);
      expect(await SecureUpdatePromptStore().postponedBuild(), 303);
      expect(storeLinks, isEmpty);

      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester);
      await settle(tester);
      expect(find.text('بعداً'), findsNothing);
    });

    group('a version answer after the splash', () {
      late Completer<AppUpdate?> answer;

      Future<void> pumpLate(WidgetTester tester) async {
        // Not in setUp: pump() does not run the callbacks of a completer made there.
        answer = Completer();
        versionCheck = _VersionCheck(() => answer.future);
        await pumpApp(tester);
        await tester.pump(const Duration(seconds: 1));
        await settle(tester);
        expect(find.byType(SplashScreen), findsNothing);
      }

      Future<void> comeBack(WidgetTester tester) async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await settle(tester);
      }

      testWidgets('forced: locks the open app', (tester) async {
        await pumpLate(tester);
        expect(find.byType(WebShellScreen), findsOneWidget);
        answer.complete(_forced);
        await settle(tester);
        expect(find.byType(ForceUpdateScreen), findsOneWidget);
        // Behind the lock, but still painted (see _openForceUpdate) and out of reach.
        expect(find.byType(WebShellScreen), findsOneWidget);
        expect(find.byType(WebShellScreen).hitTestable(), findsNothing);
      });

      testWidgets('forced: back leaves the app, not the lock', (tester) async {
        final exits = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') exits.add(call.method);
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
        await pumpLate(tester);
        answer.complete(_forced);
        await settle(tester);
        await tester.binding.handlePopRoute();
        await settle(tester);
        expect(exits, hasLength(1));
        expect(find.byType(ForceUpdateScreen), findsOneWidget);
      });

      testWidgets('optional: offers the update over the portal', (tester) async {
        await pumpLate(tester);
        answer.complete(_optional);
        await settle(tester);
        expect(find.text('بعداً'), findsOneWidget);
        expect(platform.webViews, hasLength(1));
      });

      testWidgets('none or a failure: nothing happens', (tester) async {
        await pumpLate(tester);
        answer.completeError(Exception('HTTP 500'));
        await settle(tester);
        expect(find.byType(WebShellScreen), findsOneWidget);
        expect(platform.webViews, hasLength(1));
      });

      testWidgets('does not lock a run that a payment link started', (tester) async {
        links.add(Uri.parse('lims://$_package/payment?status=success&tracking=TRX-1'));
        await pumpLate(tester);
        platform.webView.load();
        await tester.pump();
        expect(payments.pending.value, isNull, reason: 'the portal has the result');
        answer.complete(_forced);
        await settle(tester);
        expect(find.byType(ForceUpdateScreen), findsNothing);
      });

      testWidgets('work that was running does not open a way past the lock', (tester) async {
        await pumpLate(tester);
        final portal = Completer<Uri?>();
        server.answer = () => portal.future;
        platform.webView
          ..startLoad()
          ..fail();
        await tester.pump();
        await tester.tap(find.text('تلاش مجدد'));
        await tester.pump();

        answer.complete(_forced);
        await settle(tester);
        expect(find.byType(ForceUpdateScreen), findsOneWidget);
        portal.complete(_new);
        await settle(tester);
        expect(find.byType(ForceUpdateScreen), findsOneWidget);
        expect(platform.webViews, hasLength(1));

        answer = Completer()..complete(null);
        await comeBack(tester);
        expect(find.byType(ForceUpdateScreen), findsNothing);
        expect(platform.webView.initialUrl, _new);
      });

      testWidgets('after the lock the app goes on where it was, not where it started', (tester) async {
        await pumpLate(tester);
        server.answer = () async => _new;
        platform.webView
          ..startLoad()
          ..fail();
        await tester.pump();
        await tester.tap(find.text('تلاش مجدد'));
        await settle(tester);
        expect(platform.webView.initialUrl, _new);

        answer.complete(_forced);
        await settle(tester);
        final opened = platform.webViews.length;
        answer = Completer()..complete(null);
        await comeBack(tester);
        expect(find.byType(WebShellScreen), findsOneWidget);
        expect(platform.webView.initialUrl, _new);
        expect(platform.webViews, hasLength(opened), reason: 'the same page, not a new WebView');
      });
    });

    testWidgets('the public app without an academy asks for one', (tester) async {
      config = _public;
      await pumpApp(tester);
      expect(find.byType(AcademyDiscoveryScreen), findsOneWidget);
      expect(platform.webViews, isEmpty);
    });

    testWidgets('a national code of two academies: the chosen portal opens, also at the next start', (tester) async {
      config = _public;
      final own = Uri.parse('https://my.academy.com/');
      academies.answer = [_academy, Academy(id: '42', name: 'زبان نو', baseUri: own, isVerified: true)];
      await pumpApp(tester);
      await tester.enterText(find.byType(TextFormField), '۰۰۱۲۳۴۵۶۷۹');
      await tester.tap(find.widgetWithText(FilledButton, 'ورود'));
      await settle(tester);
      expect(academies.asked, ['0012345679']);

      await tester.tap(find.text('زبان نو'));
      await settle(tester);
      await settle(tester);
      expect(platform.webView.initialUrl, own);

      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester);
      expect(platform.webView.initialUrl, own);
      expect(academies.asked, hasLength(1));
    });

    testWidgets('an unknown national code leads to the QR code', (tester) async {
      config = _public;
      await pumpApp(tester);
      await tester.enterText(find.byType(TextFormField), '0012345679');
      await tester.tap(find.widgetWithText(FilledButton, 'ورود'));
      await settle(tester);
      expect(find.textContaining('کیوآر کد آموزشگاه را اسکن کنید'), findsWidgets);
      expect(platform.webViews, isEmpty);
    });

    testWidgets('changing the academy leaves nothing of the first one behind', (tester) async {
      config = _public;
      await AcademyStore().save(_academy);
      await SessionStore().writeToken('secret');
      await pumpApp(tester);
      platform.webView.startLoad();
      links.add(Uri.parse('lims://$_package/payment?status=success&tracking=TRX-1'));
      expect(payments.pending.value, isNotNull);

      unawaited(platform.webView.callBridge('academy.switch'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'تغییر آموزشگاه'));
      await settle(tester);

      expect(find.byType(AcademyDiscoveryScreen), findsOneWidget);
      expect(await AcademyStore().load(), isNull);
      expect(await SessionStore().readToken(), isNull);
      expect(payments.pending.value, isNull);
      expect(messaging.deletes, 1);
      expect(platform.cleared, ['cookies', 'storage']);
    }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS}));

    testWidgets('a broken build says so instead of hanging', (tester) async {
      config = {..._dedicated, 'appMode': 'unknown'};
      await pumpApp(tester);
      expect(find.textContaining('پیکربندی برنامه نامعتبر است'), findsOneWidget);
    });
  });
}
