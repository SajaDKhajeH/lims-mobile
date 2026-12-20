import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'app_update.dart';

/// Remembers "Later" on the optional update dialog, per release build.
abstract interface class UpdatePromptStore {
  /// The latestBuildNumber the user postponed last, or null.
  Future<int?> postponedBuild();

  Future<void> postpone(int latestBuildNumber);
}

/// The optional dialog is shown unless the user already postponed this very
/// build; a newer release asks again. Forced updates never reach the dialog.
bool shouldOfferOptionalUpdate(AppUpdate update, int? postponedBuild) =>
    !update.isForce && postponedBuild != update.latestBuildNumber;

/// Keystore-backed storage, like the other stores in this app.
class SecureUpdatePromptStore implements UpdatePromptStore {
  SecureUpdatePromptStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'update_postponed_build';

  final FlutterSecureStorage _storage;

  @override
  Future<int?> postponedBuild() async {
    try {
      final raw = await _storage.read(key: _key);
      return raw == null ? null : int.tryParse(raw);
    } catch (e) {
      // Keystore reset (e.g. after a backup restore): ask again.
      debugPrint('UpdatePromptStore: unreadable value: $e');
      return null;
    }
  }

  @override
  Future<void> postpone(int latestBuildNumber) async {
    try {
      await _storage.write(key: _key, value: '$latestBuildNumber');
    } catch (e) {
      debugPrint('UpdatePromptStore: could not save: $e');
    }
  }
}
