import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/bridge/blob_download_script.dart';
import 'package:student_shell/core/download/blob_download_receiver.dart';
import 'package:student_shell/core/download/download_saver.dart';
import 'package:student_shell/core/tenant/tenant_config.dart';

class _FakeSaver implements DownloadSaver {
  List<int>? bytes;
  String? name;
  String? mimeType;
  Object? error;

  @override
  Future<SavedDownload> save(File file, {required String name, required String mimeType}) async {
    if (error case final error?) throw error;
    bytes = await file.readAsBytes();
    this.name = name;
    this.mimeType = mimeType;
    return SavedDownload(name: name, uri: 'content://downloads/1');
  }

  @override
  Future<bool> open(SavedDownload download) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late _FakeSaver saver;
  late List<SavedDownload> saved;
  late int failures;
  late BlobDownloadReceiver receiver;

  List<FileSystemEntity> leftovers() {
    final folder = Directory('${root.path}/blob_downloads');
    return folder.existsSync() ? folder.listSync() : [];
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('blob_download_test');
    saver = _FakeSaver();
    saved = [];
    failures = 0;
    receiver = BlobDownloadReceiver(
      saver: saver,
      onSaved: saved.add,
      onFailed: () => failures++,
      tempRoot: root,
    );
  });

  tearDown(() => root.delete(recursive: true));

  Map<String, Object> info(int size, {String name = 'تکلیف.pdf', String type = 'application/pdf'}) =>
      {'name': name, 'mimeType': type, 'size': size};

  test('joins the parts in order and deletes the temporary file', () async {
    final id = await receiver.begin(info(6));
    expect(await receiver.chunk(id, base64Encode([1, 2, 3, 4])), isTrue);
    expect(await receiver.chunk(id, base64Encode([5, 6])), isTrue);
    expect(await receiver.end(id), isTrue);

    expect(saver.bytes, [1, 2, 3, 4, 5, 6]);
    expect(saver.name, 'تکلیف.pdf');
    expect(saver.mimeType, 'application/pdf');
    expect(saved, hasLength(1));
    expect(failures, 0);
    expect(leftovers(), isEmpty);
  });

  test('two files at the same time do not mix', () async {
    final a = await receiver.begin(info(1, name: 'a.txt'));
    final b = await receiver.begin(info(1, name: 'b.txt'));
    await receiver.chunk(b, base64Encode([2]));
    await receiver.chunk(a, base64Encode([1]));
    await receiver.end(a);
    expect((saver.name, saver.bytes!.single), ('a.txt', 1));
    await receiver.end(b);
    expect((saver.name, saver.bytes!.single), ('b.txt', 2));
  });

  test('an incomplete file is not saved', () async {
    final id = await receiver.begin(info(10));
    await receiver.chunk(id, base64Encode([1]));
    expect(await receiver.end(id), isFalse);
    expect(saver.bytes, isNull);
    expect(failures, 1);
    expect(leftovers(), isEmpty);
  });

  test('more data than announced, or invalid data, stops the transfer once', () async {
    final id = await receiver.begin(info(2));
    expect(await receiver.chunk(id, base64Encode([1, 2, 3])), isFalse);
    expect(await receiver.chunk(id, base64Encode([1])), isFalse);
    expect(await receiver.end(id), isFalse);
    expect(failures, 1);

    final other = await receiver.begin(info(2));
    expect(await receiver.chunk(other, '***'), isFalse);
    expect(failures, 2);
    expect(leftovers(), isEmpty);
  });

  test('refuses a file that is too large or has no size', () async {
    expect(await receiver.begin(info(BlobDownloadReceiver.maxBytes + 1)), isNull);
    expect(await receiver.begin({'name': 'a'}), isNull);
    expect(await receiver.begin('x'), isNull);
    expect(failures, 2);
  });

  test('a failed save is reported and cleaned up', () async {
    saver.error = PlatformException(code: 'save_failed');
    final id = await receiver.begin(info(0));
    expect(await receiver.end(id), isFalse);
    expect(failures, 1);
    expect(saved, isEmpty);
    expect(leftovers(), isEmpty);
  });

  test('abort reports a failure, also before begin; cancelAll is silent', () async {
    await receiver.abort(null);
    expect(failures, 1);
    await receiver.abort(await receiver.begin(info(1)));
    expect(failures, 2);

    final id = await receiver.begin(info(1));
    await receiver.cancelAll();
    expect(await receiver.chunk(id, base64Encode([1])), isFalse);
    await receiver.abort(id);
    expect(failures, 2);
    expect(leftovers(), isEmpty);
  });

  test('files of an earlier run are deleted', () async {
    final old = File('${root.path}/blob_downloads/99')..createSync(recursive: true);
    await receiver.begin(info(1));
    expect(old.existsSync(), isFalse);
    await receiver.cancelAll();
  });

  test('file names are safe', () {
    String safe(Object? raw) => BlobDownloadReceiver.safeFileName(raw);
    expect(safe('جزوهٔ جلسه ۱.pdf'), 'جزوهٔ جلسه ۱.pdf');
    expect(safe('../../etc/passwd'), isNot(contains('/')));
    expect(safe('photo\u202Egpj.apk'), 'photo_gpj.apk');
    expect(safe('  ..  '), 'download');
    expect(safe(null), 'download');
    final long = safe('${'ا' * 300}.pdf');
    expect(long, hasLength(100));
    expect(long, endsWith('.pdf'));
  });

  test('the parameters of a MIME type are dropped', () async {
    await receiver.end(await receiver.begin(info(0, type: 'audio/webm;codecs=opus')));
    expect(saver.mimeType, 'audio/webm');
    await receiver.end(await receiver.begin(info(0, type: '')));
    expect(saver.mimeType, 'application/octet-stream');
  });

  test('the script runs only on the portal hosts', () {
    final script = buildBlobDownloadScript(
      PortalTarget(baseUri: Uri.parse('https://portal.example.ir/'), academyCode: '1'),
    );
    expect(script.source, contains('["portal.example.ir"]'));
    expect(script.allowedOriginRules, {'https://portal.example.ir'});
  });

  group('AndroidDownloadSaver', () {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;
    late bool permissionGranted;

    setUp(() {
      calls = [];
      permissionGranted = false;
      messenger.setMockMethodCallHandler(AndroidDownloadSaver.channel, (call) async {
        calls.add(call);
        if (!permissionGranted) throw PlatformException(code: 'permission_required');
        return {'name': 'a (1).txt', 'uri': 'content://x/1'};
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(AndroidDownloadSaver.channel, null));

    test('asks for the storage permission of old Android versions and tries again', () async {
      final saver = AndroidDownloadSaver(requestStoragePermission: () async => permissionGranted = true);
      final result = await saver.save(File('x'), name: 'a.txt', mimeType: 'text/plain');
      expect((result.name, result.uri), ('a (1).txt', 'content://x/1'));
      expect(calls, hasLength(2));
    });

    test('fails when the permission is refused', () async {
      final saver = AndroidDownloadSaver(requestStoragePermission: () async => false);
      await expectLater(
        saver.save(File('x'), name: 'a.txt', mimeType: 'text/plain'),
        throwsA(isA<PlatformException>()),
      );
      expect(calls, hasLength(1));
    });
  });
}
