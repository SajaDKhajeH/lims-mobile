import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/update/app_update.dart';
import 'package:student_shell/core/update/update_launcher.dart';
import 'package:student_shell/ui/update/force_update_screen.dart';
import 'package:student_shell/ui/update/optional_update_dialog.dart';

const _forced = AppUpdate(
  latestVersion: '3.0.2',
  latestBuildNumber: 302,
  isForce: true,
  notes: [UpdateNote(text: 'امکان جدید', isFeature: true)],
);
const _optional = AppUpdate(latestVersion: '3.0.3', latestBuildNumber: 303, isForce: false);

Widget _host(Widget child) => MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: child),
    );

void main() {
  group('ForceUpdateScreen', () {
    late List<Uri> opened;
    late List<AppUpdate?> released;

    Future<void> pump(WidgetTester tester, Future<AppUpdate?> Function() recheck) async {
      opened = [];
      released = [];
      await tester.pumpWidget(_host(ForceUpdateScreen(
        update: _forced,
        applicationId: 'ir.unit.student',
        launcher: UpdateLauncher(launch: (uri) async {
          opened.add(uri);
          return true;
        }),
        recheck: recheck,
        onReleased: released.add,
      )));
    }

    Future<void> resume(WidgetTester tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // Not pumpAndSettle: once released, the spinner keeps running until the
      // app replaces this route.
      await tester.pump();
      await tester.pump();
    }

    testWidgets('shows the version and notes and opens the store', (tester) async {
      await pump(tester, () async => _forced);
      expect(find.textContaining('3.0.2'), findsOneWidget);
      expect(find.text('امکان جدید'), findsOneWidget);
      await tester.tap(find.text('به‌روزرسانی'));
      await tester.pump();
      expect(opened.single.toString(), 'bazaar://details?id=ir.unit.student');
    });

    testWidgets('stays while the server still forces the update', (tester) async {
      await pump(tester, () async => _forced);
      await resume(tester);
      expect(released, isEmpty);
      expect(find.byType(ForceUpdateScreen), findsOneWidget);
    });

    testWidgets('stays when the recheck fails (only the server releases it)', (tester) async {
      await pump(tester, () async => throw Exception('offline'));
      await resume(tester);
      expect(released, isEmpty);
    });

    testWidgets('releases into an optional update', (tester) async {
      await pump(tester, () async => _optional);
      await resume(tester);
      expect(released.single, same(_optional));
    });

    testWidgets('releases when the server reports no update', (tester) async {
      await pump(tester, () async => null);
      await resume(tester);
      expect(released, [null]);
    });
  });

  group('showOptionalUpdateDialog', () {
    Future<OptionalUpdateChoice?> open(WidgetTester tester, Future<void> Function() act) async {
      OptionalUpdateChoice? choice;
      await tester.pumpWidget(_host(Builder(
        builder: (context) => TextButton(
          onPressed: () async => choice = await showOptionalUpdateDialog(context, _optional),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3.0.3'), findsOneWidget);
      await act();
      await tester.pumpAndSettle();
      return choice;
    }

    testWidgets('update', (tester) async {
      expect(await open(tester, () => tester.tap(find.text('به‌روزرسانی'))), OptionalUpdateChoice.update);
    });

    testWidgets('later', (tester) async {
      expect(await open(tester, () => tester.tap(find.text('بعداً'))), OptionalUpdateChoice.later);
    });

    testWidgets('dismissing counts as later', (tester) async {
      expect(await open(tester, () => tester.tapAt(const Offset(5, 5))), OptionalUpdateChoice.later);
    });
  });
}
