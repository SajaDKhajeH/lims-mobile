import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'portal_url_service.dart';

/// Remembers the last portal address the server gave a dedicated app, for
/// starts without network or with an unreachable server.
abstract interface class PortalUrlStore {
  Future<Uri?> load();
  Future<void> save(Uri uri);
  Future<void> clear();
}

/// Keystore-backed storage, like the other stores in this app. A failure is
/// logged and never fatal: the address can always be fetched again.
class SecurePortalUrlStore implements PortalUrlStore {
  SecurePortalUrlStore({FlutterSecureStorage? storage}) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'dedicated_portal_url';

  final FlutterSecureStorage _storage;

  @override
  Future<Uri?> load() async {
    try {
      final raw = await _storage.read(key: _key);
      return raw == null ? null : parsePortalUrl(raw);
    } catch (e) {
      debugPrint('PortalUrlStore: unreadable value: $e');
      return null;
    }
  }

  @override
  Future<void> save(Uri uri) => _guard(() => _storage.write(key: _key, value: '$uri'));

  @override
  Future<void> clear() => _guard(() => _storage.delete(key: _key));

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('PortalUrlStore: could not update: $e');
    }
  }
}
