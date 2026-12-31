import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/startup/app_startup.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';
import 'package:student_shell/core/update/app_update.dart';
import 'package:student_shell/ui/splash/splash_screen.dart';
import 'package:student_shell/ui/theme/app_theme.dart';
import 'package:student_shell/ui/theme/app_tokens.dart';
import 'package:student_shell/ui/update/optional_update_dialog.dart';
import 'package:student_shell/ui/widgets/app_message.dart';
import 'package:student_shell/ui/widgets/busy_button.dart';
import 'package:student_shell/ui/widgets/lims_loading.dart';
import 'package:student_shell/ui/widgets/looping_animation.dart';

/// The values are the portal's own (design-system-summary.md), written out here
/// so that a change of the tokens cannot change them unnoticed.
const _disabled = {WidgetState.disabled};
const _hovered = {WidgetState.hovered};
const _pressed = {WidgetState.pressed};

class _FailingStartup implements AppStartup {
  int runs = 0;

  @override
  Future<StartupResult> run({void Function(TenantConfig tenant)? onTenantLoaded}) async {
    runs++;
    throw Exception('broken');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(Widget child, {Color? primary, bool reduceMotion = false}) => MaterialApp(
      theme: AppTheme.light(primaryOverride: primary),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: Directionality(textDirection: TextDirection.rtl, child: app!),
      ),
      home: child is Scaffold || child is SplashScreen ? child : Scaffold(body: Center(child: child)),
    );

void main() {
  group('theme', () {
    test('the primary scale is the one of the portal', () {
      final scale = PrimaryScale.of(AppColors.primary);
      expect(scale.shade50, const Color(0xFFE6F5F7));
      expect(scale.shade100, const Color(0xFFB0E1E5));
      expect(scale.shade500, const Color(0xFF009EAA));
      expect(scale.shade600, const Color(0xFF00909B));
      expect(scale.shade700, const Color(0xFF007079));
    });

    test('primary button', () {
      final style = AppTheme.light().filledButtonTheme.style!;
      expect(style.backgroundColor!.resolve({}), const Color(0xFF009EAA));
      expect(style.backgroundColor!.resolve(_hovered), const Color(0xFF00909B));
      expect(style.backgroundColor!.resolve(_pressed), const Color(0xFF007079));
      expect(style.backgroundColor!.resolve(_disabled), const Color(0xFF009EAA).withValues(alpha: 0.5));
      expect(style.foregroundColor!.resolve(_disabled), Colors.white);
    });

    test('secondary button', () {
      final style = AppTheme.light().outlinedButtonTheme.style!;
      expect(style.backgroundColor!.resolve({}), Colors.white);
      expect(style.backgroundColor!.resolve(_hovered), const Color(0xFFE6F5F7));
      expect(style.backgroundColor!.resolve(_pressed), const Color(0xFFB0E1E5));
      expect(style.side!.resolve({}), const BorderSide(color: Color(0xFF009EAA)));
      expect(style.side!.resolve(_disabled)!.color, const Color(0xFF009EAA).withValues(alpha: 0.5));
    });

    test('text button', () {
      final style = AppTheme.light().textButtonTheme.style!;
      expect(style.backgroundColor!.resolve({})!.a, 0);
      expect(style.backgroundColor!.resolve(_disabled)!.a, 0);
      expect(style.backgroundColor!.resolve(_pressed), const Color(0xFFB0E1E5));
      expect(style.foregroundColor!.resolve(_pressed), const Color(0xFF007079));
    });

    test("an academy's own color replaces the primary in every state", () {
      const own = Color(0xFFC00000);
      final theme = AppTheme.light(primaryOverride: own);
      final style = theme.filledButtonTheme.style!;
      expect(theme.colorScheme.primary, own);
      expect(style.backgroundColor!.resolve({}), own);
      expect(style.backgroundColor!.resolve(_pressed), const Color(0xFF880000));
      expect(theme.outlinedButtonTheme.style!.side!.resolve({})!.color, own);
      expect(theme.tabBarTheme.labelColor, own);
    });

    testWidgets('sizes of buttons and inputs', (tester) async {
      await tester.pumpWidget(_host(Column(
        children: [
          FilledButton(onPressed: () {}, child: const Text('ورود')),
          TextField(
            style: AppTheme.light().textTheme.bodyMedium,
            decoration: const InputDecoration(hintText: 'کد ملی', prefixIcon: Icon(Icons.badge_outlined)),
          ),
        ],
      )));
      final button = find.descendant(of: find.byType(FilledButton), matching: find.byType(Material));
      expect(tester.getSize(button).height, 40);
      expect(tester.widget<Material>(button).shape, const RoundedRectangleBorder(borderRadius: AppRadii.button));
      expect(tester.getSize(find.byType(TextField)).height, 48);
    });
  });

  group('busy button', () {
    testWidgets('keeps its color, shows dots and ignores taps', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(BusyButton(label: 'ورود', isBusy: true, onPressed: () => taps++)));
      expect(find.byType(LoadingDots), findsOneWidget);
      expect(find.text('ورود'), findsNothing);
      expect(find.bySemanticsLabel('ورود'), findsOneWidget);
      final button = find.descendant(of: find.byType(FilledButton), matching: find.byType(Material));
      expect(tester.widget<Material>(button).color, AppColors.primary);
      await tester.tap(find.byType(FilledButton));
      expect(taps, 0);

      await tester.pumpWidget(_host(BusyButton(label: 'ورود', onPressed: () => taps++)));
      await tester.tap(find.text('ورود'));
      expect(taps, 1);
    });
  });

  group('LIMS animation', () {
    test('the dot goes 5 units down and back', () {
      expect(LimsLoading.dotOffset(0), 0);
      expect(LimsLoading.dotOffset(0.25), closeTo(2.5, 0.01));
      expect(LimsLoading.dotOffset(0.5), 5);
      expect(LimsLoading.dotOffset(0.75), closeTo(2.5, 0.01));
      expect(LimsLoading.dotOffset(1), 0);
      // ease-in-out: slow at both ends.
      expect(LimsLoading.dotOffset(0.05), lessThan(0.25));
    });

    testWidgets('has the size of the portal and runs', (tester) async {
      await tester.pumpWidget(_host(const LimsLoading()));
      expect(tester.getSize(find.byType(LimsLoading)), const Size(136, 48));
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('stands still when the phone reduces motion', (tester) async {
      await tester.pumpWidget(_host(const LimsLoading(), reduceMotion: true));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(_host(const LimsLoading()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpWidget(_host(const LimsLoading(), reduceMotion: true));
      // MaterialApp fades to the new theme object first.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('moves in few steps on iOS, so that a busy phone can load the portal', (tester) async {
      double opacity() => tester.widget<Opacity>(find.byType(Opacity).first).opacity;
      await tester.pumpWidget(_host(const LoadingDots()));
      expect(tester.hasRunningAnimations, isFalse, reason: 'no frame without a step');
      final start = opacity();
      await tester.pump(LoopingAnimation.iosStep * 6);
      expect(opacity(), isNot(start));
      await tester.pumpWidget(_host(const LoadingDots(), reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(opacity(), 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    test("Android's start screen draws the same picture", () {
      String path(String file) => File(file).readAsStringSync();
      final dart = path('lib/ui/widgets/lims_loading.dart').replaceAll(RegExp(r"'\s+'"), '');
      final android = path('android/app/src/main/res/drawable/lims_splash.xml');
      final shapes = RegExp('pathData="([^"]+)"').allMatches(android).map((m) => m[1]!).toList();
      expect(shapes, hasLength(6));
      final rounded = dart.replaceAll(RegExp(r'-?\d+(?:\.\d+)?e-\d+'), '0');
      for (final shape in shapes) {
        expect(rounded, contains(shape));
      }
    });
  });

  test("the start screen of iOS has the same picture, in the middle and at the same size", () {
    const folder = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
    for (final (scale, suffix) in [(1, ''), (2, '@2x'), (3, '@3x')]) {
      final png = ByteData.sublistView(File('$folder/LaunchImage$suffix.png').readAsBytesSync());
      expect((png.getUint32(16), png.getUint32(20)), (136 * scale, 48 * scale), reason: 'scale $scale');
    }
    final screen = File('ios/Runner/Base.lproj/LaunchScreen.storyboard').readAsStringSync();
    expect(screen, contains('contentMode="center" image="LaunchImage"'));
    expect(screen, contains('<image name="LaunchImage" width="136" height="48"/>'));
    for (final center in ['centerX', 'centerY']) {
      expect(screen, contains('secondAttribute="$center"'));
    }
  });

  group('splash', () {
    testWidgets('an error stops the animation and can be retried', (tester) async {
      final startup = _FailingStartup();
      await tester.pumpWidget(_host(SplashScreen(startup: startup, appVersion: '3.0.0', onReady: (_) {})));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('راه‌اندازی برنامه با خطا مواجه شد.'), findsOneWidget);
      expect(find.text('نسخه 3.0.0'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.getCenter(find.byType(LimsLoading)), tester.getCenter(find.byType(SplashScreen)));

      await tester.tap(find.text('تلاش مجدد'));
      await tester.pump();
      expect(startup.runs, 2);
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_host(SplashScreen(startup: _FailingStartup(), appVersion: '3.0.0', onReady: (_) {})));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('messages have the colors of the portal and close by themselves', (tester) async {
    await tester.pumpWidget(_host(Builder(
      builder: (context) => FilledButton(
        onPressed: () => showAppMessage(
          context,
          'دانلود انجام نشد',
          kind: MessageKind.error,
          action: (label: 'تنظیمات', onPressed: () {}),
        ),
        child: const Text('پیام'),
      ),
    )));
    await tester.tap(find.text('پیام'));
    await tester.pumpAndSettle();
    expect(tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor, const Color(0xFFFCEBEC));
    expect(tester.widget<Text>(find.text('دانلود انجام نشد')).style!.color, const Color(0xFF791D26));
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('the update dialog has two buttons of the same width', (tester) async {
    const update = AppUpdate(latestVersion: '3.0.2', latestBuildNumber: 302, isForce: false);
    await tester.pumpWidget(_host(const OptionalUpdateDialog(update: update)));
    final later = tester.getSize(find.byType(OutlinedButton));
    expect(tester.getSize(find.byType(FilledButton)), later);
    expect(later.width, greaterThan(80));
  });
}
