import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persists the web session token in Android Keystore-backed storage so the
/// user stays signed in across cold starts, WebView cache clears and updates.
class SessionStore {
  SessionStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _tokenKey = 'session_token';

  final FlutterSecureStorage _storage;

  Future<String?> readToken() => _storage.read(key: _tokenKey);

  Future<void> writeToken(String token) => _storage.write(key: _tokenKey, value: token);

  Future<void> clearToken() => _storage.delete(key: _tokenKey);
}
