import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Shared Firebase identity of the platform, injected at compile time, not from
/// assets. These client options are embedded in the app; they are not server
/// credentials. Android and iOS have different values under the same names.
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static const environment = <String, String>{
    'FIREBASE_API_KEY': String.fromEnvironment('FIREBASE_API_KEY'),
    'FIREBASE_APP_ID': String.fromEnvironment('FIREBASE_APP_ID'),
    'FIREBASE_MESSAGING_SENDER_ID': String.fromEnvironment(
      'FIREBASE_MESSAGING_SENDER_ID',
    ),
    'FIREBASE_PROJECT_ID': String.fromEnvironment('FIREBASE_PROJECT_ID'),
    'FIREBASE_STORAGE_BUCKET': String.fromEnvironment(
      'FIREBASE_STORAGE_BUCKET',
    ),
  };

  /// An iOS build may have no Firebase options; the app then runs without
  /// notifications. An Android build without them is a mistake and still fails.
  static bool get isConfigured => isConfiguredIn(environment);

  @visibleForTesting
  static bool isConfiguredIn(Map<String, String> values) =>
      defaultTargetPlatform != TargetPlatform.iOS || values.values.any((value) => value.isNotEmpty);

  static Future<FirebaseApp>? _initialization;

  /// One initialization per Dart isolate. The background FCM isolate uses the
  /// same entry point and options; native Firebase reuses the default app.
  static Future<FirebaseApp> initialize() => _initialization ??= _initialize();

  static Future<FirebaseApp> _initialize() async {
    final options = optionsFromValues(environment);
    final existing = Firebase.apps.where((app) => app.name == '[DEFAULT]');
    final FirebaseApp app;
    if (existing.isNotEmpty) {
      app = existing.single;
      final actual = app.options;
      if (actual.appId != options.appId ||
          actual.apiKey != options.apiKey ||
          actual.messagingSenderId != options.messagingSenderId ||
          actual.projectId != options.projectId ||
          actual.storageBucket != options.storageBucket) {
        throw StateError(
          'Default Firebase app does not match the supplied Firebase options.',
        );
      }
    } else {
      // The only SDK initialization call site in the application.
      app = await Firebase.initializeApp(options: options);
    }
    debugPrint(
      'FirebaseBootstrap: initialized ${app.name}, appId=${app.options.appId}',
    );
    return app;
  }

  /// Validates names only in errors: never include API keys or rejected values.
  @visibleForTesting
  static FirebaseOptions optionsFromValues(Map<String, String> values) {
    for (final key in environment.keys) {
      final value = values[key];
      if (value == null ||
          value.trim().isEmpty ||
          value.contains('<') ||
          value.contains('>')) {
        throw StateError(
          'Missing or placeholder $key. Supply --dart-define-from-file=firebase.local.json.',
        );
      }
    }
    final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
    if (!RegExp(
      '^1:[0-9]+:$platform:[a-fA-F0-9]+\$',
    ).hasMatch(values['FIREBASE_APP_ID']!)) {
      throw StateError(
        'FIREBASE_APP_ID must be the $platform SDK app ID, not the package name.',
      );
    }
    if (!RegExp(
      r'^[0-9]+$',
    ).hasMatch(values['FIREBASE_MESSAGING_SENDER_ID']!)) {
      throw StateError(
        'FIREBASE_MESSAGING_SENDER_ID must be the project number.',
      );
    }
    return FirebaseOptions(
      apiKey: values['FIREBASE_API_KEY']!,
      appId: values['FIREBASE_APP_ID']!,
      messagingSenderId: values['FIREBASE_MESSAGING_SENDER_ID']!,
      projectId: values['FIREBASE_PROJECT_ID']!,
      storageBucket: values['FIREBASE_STORAGE_BUCKET']!,
    );
  }
}
