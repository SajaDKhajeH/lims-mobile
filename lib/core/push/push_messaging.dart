import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The part of Firebase Messaging this app uses, so [PushService] is testable.
abstract interface class PushMessaging {
  /// Returns the status name, for the log.
  Future<String> requestPermission();
  Future<String?> getToken();
  Future<void> deleteToken();
  Stream<String> get onTokenRefresh;

  /// The notification whose tap started the app, once.
  Future<RemoteMessage?> getInitialMessage();

  /// A notification tapped while the app was in the background.
  Stream<RemoteMessage> get onMessageOpenedApp;

  /// A message received while the app is open; Android shows nothing for it.
  Stream<RemoteMessage> get onMessage;
}

/// Keeps the classic registration token used by the backend's HTTP v1 sender.
/// firebase_messaging 17's register()/onRegistered uses a different target.
class FirebasePushMessaging implements PushMessaging {
  const FirebasePushMessaging();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;

  @override
  Future<String> requestPermission() async => (await _messaging.requestPermission()).authorizationStatus.name;

  @override
  // ignore: deprecated_member_use
  Future<String?> getToken() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _messaging.deleteToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get onTokenRefresh => _messaging.onTokenRefresh;

  @override
  Future<RemoteMessage?> getInitialMessage() => _messaging.getInitialMessage();

  @override
  Stream<RemoteMessage> get onMessageOpenedApp => FirebaseMessaging.onMessageOpenedApp;

  @override
  Stream<RemoteMessage> get onMessage => FirebaseMessaging.onMessage;
}

/// For a build without Firebase options (iOS until Firebase and APNs are set up):
/// the portal gets no token and nobody is asked for a permission.
class NoPushMessaging implements PushMessaging {
  const NoPushMessaging();

  @override
  Future<String> requestPermission() async => 'unavailable';
  @override
  Future<String?> getToken() async => null;
  @override
  Future<void> deleteToken() async {}
  @override
  Stream<String> get onTokenRefresh => const Stream.empty();
  @override
  Future<RemoteMessage?> getInitialMessage() async => null;
  @override
  Stream<RemoteMessage> get onMessageOpenedApp => const Stream.empty();
  @override
  Stream<RemoteMessage> get onMessage => const Stream.empty();
}

/// Remembers that the token must still be replaced, when the app is closed
/// before the replacement succeeded.
abstract interface class PushRotationStore {
  Future<bool> isPending();
  Future<void> setPending(bool pending);
}

class SecurePushRotationStore implements PushRotationStore {
  const SecurePushRotationStore({this._storage = const FlutterSecureStorage()});

  static const _key = 'push_token_rotation_pending';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isPending() async {
    try {
      return await _storage.read(key: _key) != null;
    } catch (e) {
      debugPrint('PushRotationStore: unreadable value: $e');
      return false;
    }
  }

  @override
  Future<void> setPending(bool pending) async {
    try {
      pending ? await _storage.write(key: _key, value: '1') : await _storage.delete(key: _key);
    } catch (e) {
      debugPrint('PushRotationStore: could not update: $e');
    }
  }
}
