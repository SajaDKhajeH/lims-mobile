import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/webview/webview_support.dart';
import 'package:student_shell/ui/shell/outdated_webview_screen.dart';

String _userAgent(String chrome) => 'Mozilla/5.0 (Linux; Android 9; wv) Version/4.0 Chrome/$chrome Mobile Safari/537.36';

void main() {
  group('WebViewSupport', () {
    Future<OutdatedWebView?> check(String userAgent) =>
        WebViewSupport(userAgent: () async => userAgent, packageName: () async => 'com.android.chrome').findOutdated();

    test('refuses only versions that cannot run the portal', () async {
      expect((await check(_userAgent('69.0.3497.100')))!.version, 69);
      expect((await check(_userAgent('79.0.3945.136')))!.version, 79);
      expect(await check(_userAgent('80.0.3987.99')), isNull);
      expect(await check(_userAgent('138.0.7204.63')), isNull);
    });

    test('an unknown version never keeps the student out', () async {
      expect(await check('Mozilla/5.0 (iPhone) AppleWebKit/605.1.15 Mobile/15E148'), isNull);
      final broken = WebViewSupport(userAgent: () async => throw Exception('no WebView'));
      expect(await broken.findOutdated(), isNull);
    });
  });

  group('OutdatedWebViewScreen', () {
    late List<String> opened;
    late Set<String> openable;
    late OutdatedWebView? current;
    late int continued;

    Future<void> pump(WidgetTester tester, String? packageName) async {
      opened = [];
      openable = {'market', 'https'};
      continued = 0;
      current = OutdatedWebView(version: 69, packageName: packageName);
      await tester.pumpWidget(MaterialApp(
        home: OutdatedWebViewScreen(
          webView: current!,
          recheck: () async => current,
          onSupported: () => continued++,
          open: (uri) async {
            opened.add('$uri');
            return openable.contains(uri.scheme);
          },
        ),
      ));
    }

    testWidgets('names the app to update and opens it in the store', (tester) async {
      await pump(tester, 'com.android.chrome');
      expect(find.textContaining('«Chrome»'), findsOneWidget);
      await tester.tap(find.text('به‌روزرسانی'));
      await tester.pump();
      expect(opened, ['market://details?id=com.android.chrome']);
    });

    testWidgets('without a store: the website, then a message', (tester) async {
      await pump(tester, null);
      openable = {};
      expect(find.textContaining('«Android System WebView»'), findsOneWidget);
      await tester.tap(find.text('به‌روزرسانی'));
      await tester.pump();
      expect(opened, [
        'market://details?id=com.google.android.webview',
        'https://play.google.com/store/apps/details?id=com.google.android.webview',
      ]);
      expect(find.textContaining('باز کردن فروشگاه ممکن نشد'), findsOneWidget);
    });

    testWidgets('goes on after the update when the student comes back', (tester) async {
      await pump(tester, 'com.android.chrome');
      Future<void> comeBack() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
      }

      await comeBack();
      expect(continued, 0);
      current = null;
      await comeBack();
      expect(continued, 1);
    });
  });
}
