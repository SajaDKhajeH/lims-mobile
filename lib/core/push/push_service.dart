import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase/firebase_bootstrap.dart';
import 'push_messaging.dart';
import 'push_notice.dart';

/// Android invokes this in a separate isolate, including after process death.
/// Keep all Firebase initialization in the shared, idempotent bootstrap.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FirebaseBootstrap.initialize();
  // Notification payloads are displayed by the Android SDK on lims_updates.
  // Data-only payloads intentionally have no automatic UI side effects.
  debugPrint('PushService: background message received');
}

/// FCM after main has initialized Firebase. Devices without Google Play
/// Services can still open the portal, but failures are observable in
/// [lastError] and the runtime log, rather than silently treated as success.
///
/// The portal registers the device, because only the portal has the student's
/// access token: it asks for the token with the bridge call `push.getToken`.
///
/// A token belongs to one signed-in student. The Messaging service gives it to
/// the student who registered it last, so after a logout it still belongs to the
/// one who left, until somebody signs in; [rotateToken] therefore replaces the
/// token on logout and on academy switch.
class PushService {
  PushService({PushMessaging? messaging, PushRotationStore? rotationStore})
      : _messaging = messaging ?? const FirebasePushMessaging(),
        _rotationStore = rotationStore ?? const SecurePushRotationStore();

  /// How long `push.getToken` waits for a token that is not there yet.
  static const tokenWaitBudget = Duration(seconds: 10);

  final PushMessaging _messaging;
  final PushRotationStore _rotationStore;

  final ValueNotifier<String?> token = ValueNotifier(null);
  final ValueNotifier<String?> lastError = ValueNotifier(null);

  /// The link of a tapped notification, until the portal screen opens it.
  final ValueNotifier<Uri?> pendingOpen = ValueNotifier(null);

  final _notices = StreamController<PushNotice>.broadcast();

  /// Messages received while the app is open.
  Stream<PushNotice> get notices => _notices.stream;

  Future<void>? _initFuture;
  Future<void>? _tokenWork;

  /// The current token was given to a signed-out student: never hand it out.
  bool _rotationPending = false;

  /// Waits only within AppStartup's budget; registration can finish later.
  Future<void> initialize() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    try {
      _messaging.onMessageOpenedApp.listen(_onTapped, onError: _onError);
      _messaging.onMessage.listen(_onMessage, onError: _onError);
      _messaging.onTokenRefresh.listen(_onToken, onError: _onError);
      final initial = await _messaging.getInitialMessage();
      if (initial != null) _onTapped(initial);

      if (await _rotationStore.isPending()) _rotationPending = true;
      // Handles POST_NOTIFICATIONS on Android 13+. Denial does not prevent a
      // registration token, but Android will not display notifications.
      debugPrint('PushService: notification permission=${await _messaging.requestPermission()}');
    } catch (error, stack) {
      _onError(error, stack);
    }
    await _obtainToken();
  }

  /// The token for the portal. Tries again when an earlier attempt failed, and
  /// returns null when there is still none after [timeout]; [token] changes
  /// when it arrives later.
  Future<String?> requestToken({Duration timeout = tokenWaitBudget}) async {
    if (token.value == null) {
      await initialize().then((_) => token.value == null ? _obtainToken() : null).timeout(timeout, onTimeout: () {});
    }
    return token.value;
  }

  /// Replaces the token, so the signed-out student's notifications no longer
  /// reach this phone. Without network the old token stays blocked here and is
  /// replaced on the next start or [requestToken].
  Future<void> rotateToken() async {
    _rotationPending = true;
    token.value = null;
    await _rotationStore.setPending(true);
    // Work that started before this call may still end with the old token.
    await _tokenWork;
    await _obtainToken();
  }

  /// A link for one academy must not open after switching to another.
  void clearPendingOpen() => pendingOpen.value = null;

  Uri? consumePendingOpen() {
    final uri = pendingOpen.value;
    pendingOpen.value = null;
    return uri;
  }

  Future<void> _obtainToken() => _tokenWork ??= _doObtainToken().whenComplete(() => _tokenWork = null);

  Future<void> _doObtainToken() async {
    try {
      if (_rotationPending) {
        await _messaging.deleteToken();
        _rotationPending = false;
        await _rotationStore.setPending(false);
      }
      final value = await _messaging.getToken();
      if (value == null || value.isEmpty) {
        throw StateError('FirebaseMessaging.getToken returned an empty registration token.');
      }
      _onToken(value);
    } catch (error, stack) {
      _onError(error, stack);
    }
  }

  void _onToken(String value) {
    if (_rotationPending) return;
    token.value = value;
    lastError.value = null;
    // Never print a device registration token into shared build/runtime logs.
    debugPrint('PushService: FCM registration token available');
  }

  void _onTapped(RemoteMessage message) {
    final uri = callbackUriOf(message);
    if (uri != null) pendingOpen.value = uri;
  }

  void _onMessage(RemoteMessage message) {
    final notice = PushNotice.fromMessage(message);
    if (notice != null) _notices.add(notice);
  }

  void _onError(Object error, StackTrace stack) {
    lastError.value = error.toString();
    debugPrint('PushService: FCM failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}
