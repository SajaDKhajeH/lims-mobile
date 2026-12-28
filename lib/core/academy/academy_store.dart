import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'academy.dart';

/// Persists the academy selected in public mode (Keystore-backed storage).
class AcademyStore {
  AcademyStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'selected_academy';
  static const _verifiedKey = 'isVerified';

  final FlutterSecureStorage _storage;

  Future<Academy?> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final academy = Academy.tryParse(decoded);
      if (academy == null || decoded[_verifiedKey] != true) return academy;
      return Academy(
        id: academy.id,
        name: academy.name,
        baseUri: academy.baseUri,
        branchCode: academy.branchCode,
        logoUrl: academy.logoUrl,
        isVerified: true,
      );
    } catch (e) {
      // Corrupt record or Keystore reset (e.g. after backup restore): treat as
      // "no academy" so the user is sent to discovery instead of crashing.
      debugPrint('AcademyStore: discarding unreadable selection: $e');
      await clear();
      return null;
    }
  }

  Future<void> save(Academy academy) =>
      _storage.write(key: _key, value: jsonEncode({...academy.toJson(), if (academy.isVerified) _verifiedKey: true}));

  Future<void> clear() => _storage.delete(key: _key);
}
