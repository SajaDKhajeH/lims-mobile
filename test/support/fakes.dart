import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:student_shell/core/portal/portal_url_store.dart';
import 'package:student_shell/core/push/push_messaging.dart';
import 'package:student_shell/networking/connectivity_service.dart';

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

class FakePortalUrlStore implements PortalUrlStore {
  FakePortalUrlStore([this.value]);
  Uri? value;
  @override
  Future<Uri?> load() async => value;
  @override
  Future<void> save(Uri uri) async => value = uri;
  @override
  Future<void> clear() async => value = null;
}

class FakeConnectivity extends ConnectivityService {
  bool online = true;
  @override
  bool get isOnline => online;
  @override
  Future<void> start() async {}
  void set(bool value) {
    online = value;
    notifyListeners();
  }
}

/// Sets the phone to reduced motion for this test. The loading animation never
/// ends otherwise, so `pumpAndSettle` would wait forever.
void reduceMotion() {
  final dispatcher = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher
    ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
}
