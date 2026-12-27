import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/ui/shell/web_dialogs.dart';

void main() {
  test('reports a closed dialog', () async {
    expect(await closeTopDialog((_) async => true), isTrue);
  });

  test('back works as usual when nothing was closed', () async {
    expect(await closeTopDialog((_) async => false), isFalse);
    expect(await closeTopDialog((_) async => null), isFalse);
  });

  test('back works as usual when the script fails', () async {
    expect(await closeTopDialog((_) async => throw StateError('no page')), isFalse);
  });

  test('a page that does not answer does not block back', () async {
    final result = closeTopDialog(
      (_) => Completer<Object?>().future,
      timeout: const Duration(milliseconds: 10),
    );
    expect(await result, isFalse);
  });
}
