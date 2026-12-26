import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/ui/shell/external_links.dart';

void main() {
  final link = Uri.parse('mailto:test@example.com');

  test('returns what the launcher returns', () async {
    final opened = <Uri>[];
    Future<bool> launch(Uri uri) async {
      opened.add(uri);
      return true;
    }

    expect(await openExternally(link, launch: launch), isTrue);
    expect(opened, [link]);
    expect(await openExternally(link, launch: (_) async => false), isFalse);
  });

  test('a link that no app handles is false, not an exception', () async {
    Future<bool> launch(Uri _) => throw PlatformException(code: 'ACTIVITY_NOT_FOUND');

    expect(await openExternally(link, launch: launch), isFalse);
  });
}
