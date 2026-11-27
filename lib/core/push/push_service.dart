import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase/firebase_bootstrap.dart';

/// Android invokes this in a separate isolate, including after process death.
/// Keep all Firebase initialization in the shared, idempotent bootstrap.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await FirebaseBootstrap.initialize();
  // Notification payloads are displayed by the Android SDK on lims_updates.
  // Data-only payloads intentionally have no automatic UI side effects.
  debugPrint('PushService: background message received');
}

/// FCM registration after main has initialized Firebase. Devices without Google
/// Play Services can still open the portal, but failures are observable in
/// [lastError] and the runtime log, rather than silently treated as success.
class PushService {
  final ValueNotifier<String?> token = ValueNotifier(null);
  final ValueNotifier<String?> lastError = ValueNotifier(null);

  Future<void>? _initFuture;

  /// Waits only within AppStartup's budget; registration can finish later.
  Future<void> initialize() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    try {
      final messaging = FirebaseMessaging.instance;
      // Handles POST_NOTIFICATIONS on Android 13+. Denial does not prevent a
      // registration token, but Android will not display notifications.
      final settings = await messaging.requestPermission();
      debugPrint(
        'PushService: notification permission=${settings.authorizationStatus.name}',
      );
      // Keep the classic registration token used by the backend HTTP v1 sender.
      // firebase_messaging 17's register()/onRegistered uses a different target.
      // ignore: deprecated_member_use
      messaging.onTokenRefresh.listen(_onToken, onError: _onError);
      // ignore: deprecated_member_use
      final registeredToken = await messaging.getToken();
      if (registeredToken == null || registeredToken.isEmpty) {
        throw StateError(
          'FirebaseMessaging.getToken returned an empty registration token.',
        );
      }
      _onToken(registeredToken);
    } catch (error, stack) {
      _onError(error, stack);
    }
  }

  void _onToken(String value) {
    token.value = value;
    lastError.value = null;
    // Never print a device registration token into shared build/runtime logs.
    debugPrint('PushService: FCM registration token available');
  }

  void _onError(Object error, StackTrace stack) {
    lastError.value = error.toString();
    debugPrint('PushService: FCM registration failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}
