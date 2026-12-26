import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/bridge/js_bridge.dart';
import 'package:student_shell/core/push/push_messaging.dart';
import 'package:student_shell/core/push/push_notice.dart';
import 'package:student_shell/core/push/push_service.dart';

/// Like FCM: the token stays the same until it is deleted.
class FakeMessaging implements PushMessaging {
  int generation = 1;
  int deletes = 0;
  bool online = true;
  Completer<void>? tokenGate;
  Completer<void>? permissionGate;
  RemoteMessage? initial;

  final refresh = StreamController<String>.broadcast(sync: true);
  final opened = StreamController<RemoteMessage>.broadcast(sync: true);
  final messages = StreamController<RemoteMessage>.broadcast(sync: true);

  @override
  Future<String> requestPermission() async {
    await permissionGate?.future;
    return 'authorized';
  }

  @override
  Future<String?> getToken() async {
    final value = 'token-$generation';
    await tokenGate?.future;
    if (!online) throw Exception('SERVICE_NOT_AVAILABLE');
    return value;
  }

  @override
  Future<void> deleteToken() async {
    if (!online) throw Exception('SERVICE_NOT_AVAILABLE');
    deletes++;
    generation++;
  }

  @override
  Future<RemoteMessage?> getInitialMessage() async => initial;

  @override
  Stream<String> get onTokenRefresh => refresh.stream;
  @override
  Stream<RemoteMessage> get onMessageOpenedApp => opened.stream;
  @override
  Stream<RemoteMessage> get onMessage => messages.stream;
}

class FakeRotationStore implements PushRotationStore {
  bool pending = false;

  @override
  Future<bool> isPending() async => pending;
  @override
  Future<void> setPending(bool value) async => pending = value;
}

RemoteMessage message({String? url, String? title, String? body}) => RemoteMessage(
      data: {'callbackUrl': ?url},
      notification: title == null && body == null ? null : RemoteNotification(title: title, body: body),
    );

void main() {
  late FakeMessaging messaging;
  late FakeRotationStore store;
  late PushService service;

  setUp(() {
    messaging = FakeMessaging();
    store = FakeRotationStore();
    service = PushService(messaging: messaging, rotationStore: store);
  });

  group('token', () {
    test('is available after start and follows FCM refreshes', () async {
      await service.initialize();
      expect(service.token.value, 'token-1');
      messaging.refresh.add('token-refreshed');
      expect(await service.requestToken(), 'token-refreshed');
      expect(messaging.deletes, 0);
    });

    test('a failed start is retried when the portal asks', () async {
      messaging.online = false;
      await service.initialize();
      expect(service.token.value, isNull);
      expect(service.lastError.value, isNotNull);
      messaging.online = true;
      expect(await service.requestToken(), 'token-1');
      expect(service.lastError.value, isNull);
    });

    test('the portal gets null in time, and the token later through the notifier', () async {
      messaging.permissionGate = Completer();
      expect(await service.requestToken(timeout: const Duration(milliseconds: 10)), isNull);
      final arrived = Completer<String?>();
      service.token.addListener(() => arrived.complete(service.token.value));
      messaging.permissionGate!.complete();
      expect(await arrived.future, 'token-1');
    });
  });

  group('rotation on logout', () {
    test('the next student gets a new token', () async {
      await service.initialize();
      final rotation = service.rotateToken();
      expect(service.token.value, isNull, reason: 'blocked at once');
      await rotation;
      expect(service.token.value, 'token-2');
      expect(store.pending, isFalse);
    });

    test('offline: the old token is never handed out, also after a restart', () async {
      await service.initialize();
      messaging.online = false;
      await service.rotateToken();
      expect(await service.requestToken(), isNull);
      messaging.refresh.add('token-1');
      expect(service.token.value, isNull);
      expect(store.pending, isTrue);

      final restarted = PushService(messaging: messaging, rotationStore: store);
      await restarted.initialize();
      expect(restarted.token.value, isNull);

      messaging.online = true;
      expect(await restarted.requestToken(), 'token-2');
      expect(store.pending, isFalse);
    });

    test('a token request that was already running cannot bring the old token back', () async {
      messaging.tokenGate = Completer();
      final start = service.initialize();
      await pumpEventQueue();
      final rotation = service.rotateToken();
      final seen = <String?>[];
      service.token.addListener(() => seen.add(service.token.value));
      messaging.tokenGate!.complete();
      await Future.wait([start, rotation]);
      expect(seen, ['token-2']);
    });

    test('a logout while the pending flag is still being read is not lost', () async {
      final start = service.initialize();
      final rotation = service.rotateToken();
      await Future.wait([start, rotation]);
      expect(messaging.deletes, greaterThanOrEqualTo(1));
      expect(service.token.value, isNot('token-1'));
      expect(store.pending, isFalse);
    });

    test('two calls end with a usable token', () async {
      await service.initialize();
      await Future.wait([service.rotateToken(), service.rotateToken()]);
      expect(service.token.value, 'token-${messaging.generation}');
      expect(store.pending, isFalse);
    });
  });

  group('notification tap', () {
    test('keeps the link that started the app until it is consumed', () async {
      messaging.initial = message(url: 'https://my.unit.test/quiz/1');
      await service.initialize();
      expect(service.consumePendingOpen(), Uri.parse('https://my.unit.test/quiz/1'));
      expect(service.pendingOpen.value, isNull);
    });

    test('the link is known before the permission prompt is answered', () async {
      messaging
        ..initial = message(url: 'https://my.unit.test/')
        ..permissionGate = Completer();
      unawaited(service.initialize());
      await pumpEventQueue();
      expect(service.pendingOpen.value, isNotNull);
    });

    test('a tap in the background, and an academy switch', () async {
      await service.initialize();
      messaging.opened.add(message(url: 'https://my.unit.test/a'));
      expect(service.pendingOpen.value, Uri.parse('https://my.unit.test/a'));
      service.clearPendingOpen();
      expect(service.pendingOpen.value, isNull);
      messaging.opened.add(message());
      expect(service.pendingOpen.value, isNull);
    });

    test('only https links are accepted', () {
      expect(callbackUriOf(message(url: ' https://my.unit.test/a?b=1 ')), Uri.parse('https://my.unit.test/a?b=1'));
      for (final url in [
        'http://my.unit.test/', 'javascript:alert(1)', 'myapp://orders/42', 'file:///etc/hosts', '/quiz/1',
        'https://', 'https://my.unit.test@evil.test/', '', null,
      ]) {
        expect(callbackUriOf(message(url: url)), isNull, reason: '$url');
      }
    });
  });

  group('message while the app is open', () {
    test('is passed on with its link', () async {
      await service.initialize();
      final next = service.notices.first;
      messaging.messages.add(message(title: ' عنوان ', body: 'متن', url: 'https://my.unit.test/a'));
      final notice = await next;
      expect((notice.title, notice.body, notice.openUri), ('عنوان', 'متن', Uri.parse('https://my.unit.test/a')));
    });

    test('a data-only message shows nothing', () {
      expect(PushNotice.fromMessage(message(url: 'https://my.unit.test/a')), isNull);
      expect(PushNotice.fromMessage(message(title: '', body: ' ')), isNull);
    });
  });

  test('the portal event name is part of the contract and carries no token', () {
    expect(JsBridge.pushTokenEventScript, "window.dispatchEvent(new Event('nativepushtoken'));");
  });
}
