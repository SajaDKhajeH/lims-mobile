import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'tenant_config.dart';

/// Loads the single tenant baked into this binary.
///
/// `build_system/build_tenant.py` writes the active tenant's config to
/// [assetPath] before invoking `flutter build`, so the same Dart code serves
/// all 400+ tenants with no runtime tenant switching.
class TenantManager {
  TenantManager._(this.config);

  static const assetPath = 'assets/tenant/tenant_config.json';

  static TenantManager? _instance;

  /// The loaded tenant. Only valid after [load] completes.
  static TenantManager get instance {
    final instance = _instance;
    if (instance == null) {
      throw StateError('TenantManager.load() must be awaited before use');
    }
    return instance;
  }

  final TenantConfig config;

  /// Reads and validates the bundled config. Pass [bundle] in tests.
  static Future<TenantManager> load({AssetBundle? bundle}) async {
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    _instance = TenantManager._(parse(raw));
    return _instance!;
  }

  /// Parses raw JSON into a [TenantConfig]. Exposed for unit tests.
  static TenantConfig parse(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const TenantConfigException('tenant_config.json root must be an object');
    }
    return TenantConfig.fromJson(decoded);
  }
}
