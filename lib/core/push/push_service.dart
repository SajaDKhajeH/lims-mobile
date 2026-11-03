import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Firebase Messaging bootstrap (MIGRATION_SPEC.md §3.1 task 2).
///
/// Never blocks or fails startup: many Cafe Bazaar users have no Google Play
/// Services, and dev builds have no google-services.json. In those cases
/// [token] simply stays null. The notification permission prompt is NOT shown
/// here (it would stall the splash); request it later from a user action.
class PushService {
  final ValueNotifier<String?> token = ValueNotifier(null);

  Future<void>? _initFuture;

  /// Starts initialization once. Callers may await it with their own timeout;
  /// it keeps running in the background and updates [token] when done.
  Future<void> initialize() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      // Deliberately the classic registration token: firebase_messaging 17's
      // register()/onRegistered yields a Firebase Installation ID instead,
      // which the backend's existing send path does not target. Migrate both
      // sides together.
      // ignore: deprecated_member_use
      token.value = await messaging.getToken();
      // ignore: deprecated_member_use
      messaging.onTokenRefresh.listen((t) => token.value = t);
    } catch (e) {
      debugPrint('PushService: FCM unavailable ($e)');
    }
  }
}
