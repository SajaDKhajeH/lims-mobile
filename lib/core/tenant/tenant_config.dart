import 'dart:ui' show Color;

/// The kind of app a tenant ships. Mirrors the legacy `AppType` values
/// (3 = student, 16 = parent) from MobileAppSpecialMaker.
enum TenantAppType {
  student,
  parent;

  static TenantAppType parse(String? raw) => switch (raw) {
        'parent' => TenantAppType.parent,
        _ => TenantAppType.student,
      };
}

/// MIGRATION_SPEC.md §1 tenant modes.
enum AppMode {
  /// One academy per binary; the portal URL is fixed in the config.
  dedicated,

  /// The general app (ir.nscom.lims.student): the user picks an academy via
  /// national-code lookup or QR, and the choice is persisted.
  public;

  static AppMode parse(String? raw) => switch (raw) {
        null || 'dedicated' => AppMode.dedicated,
        'public' => AppMode.public,
        _ => throw TenantConfigException('"appMode" must be "dedicated" or "public", got "$raw"'),
      };
}

/// What the WebView loads and which hosts it trusts. Comes from the config in
/// dedicated mode and from the selected academy in public mode.
class PortalTarget {
  PortalTarget({
    required this.baseUri,
    required this.academyCode,
    Set<String> extraHosts = const {},
  }) : allowedHosts = {baseUri.host.toLowerCase(), ...extraHosts.map((h) => h.toLowerCase())};

  final Uri baseUri;
  final String academyCode;

  /// Hosts allowed to render inside the WebView and talk to the JS bridge.
  final Set<String> allowedHosts;

  bool isAllowedHost(Uri uri) =>
      uri.scheme == 'https' && allowedHosts.contains(uri.host.toLowerCase());
}

/// Public-mode settings.
class PublicConfig {
  const PublicConfig({required this.allowedDomains, this.lookupUri});

  /// National Code Lookup API. Null means the lookup is not configured; the
  /// app then falls back to a mock in debug builds only.
  final Uri? lookupUri;

  /// Registrable domains academies may live under (e.g. `nscom.ir`). Scanned
  /// QR codes and lookup results outside these are rejected.
  final List<String> allowedDomains;

  bool isAllowedAcademyUri(Uri uri) {
    if (uri.scheme != 'https' || uri.host.isEmpty) return false;
    final host = uri.host.toLowerCase();
    return allowedDomains.any((d) => host == d || host.endsWith('.$d'));
  }
}

/// Immutable, validated view of `tenant_config.json`.
///
/// The build system copies the selected tenant's config to
/// `assets/tenant/tenant_config.json` before every build, so at runtime there
/// is exactly one tenant per binary.
class TenantConfig {
  const TenantConfig({
    required this.tenantId,
    required this.applicationId,
    required this.appName,
    required this.appType,
    required this.appMode,
    required this.tokenStorageKey,
    this.dedicatedTarget,
    this.publicConfig,
    this.primaryColorOverride,
  });

  /// Stable slug used as the folder name under `tenants/`.
  final String tenantId;

  /// Android applicationId, e.g. `ir.nscom.lims.student`.
  final String applicationId;

  /// Display name (Persian), used for the launcher label and in-app titles.
  final String appName;

  final TenantAppType appType;
  final AppMode appMode;

  /// localStorage key the web app reads its session token from.
  final String tokenStorageKey;

  /// Non-null exactly when [appMode] is [AppMode.dedicated].
  final PortalTarget? dedicatedTarget;

  /// Non-null exactly when [appMode] is [AppMode.public].
  final PublicConfig? publicConfig;

  /// Optional per-tenant brand color. Null means the design-system primary.
  final Color? primaryColorOverride;

  bool get isPublic => appMode == AppMode.public;

  /// Copy with a different dedicated portal (used by debug-only DevOverrides).
  TenantConfig withDedicatedTarget(PortalTarget target) => TenantConfig(
        tenantId: tenantId,
        applicationId: applicationId,
        appName: appName,
        appType: appType,
        appMode: appMode,
        tokenStorageKey: tokenStorageKey,
        dedicatedTarget: target,
        publicConfig: publicConfig,
        primaryColorOverride: primaryColorOverride,
      );

  /// Parses and validates the raw JSON. Throws [TenantConfigException] with a
  /// field-specific message so a broken tenant fails loudly at startup (and in
  /// CI, where the build script runs the same checks).
  factory TenantConfig.fromJson(Map<String, dynamic> json) {
    String requireString(String key, [Map<String, dynamic>? source]) {
      final value = (source ?? json)[key];
      if (value is! String || value.trim().isEmpty) {
        throw TenantConfigException('Missing or empty "$key"');
      }
      return value.trim();
    }

    final appMode = AppMode.parse(json['appMode'] as String?);
    final bridge = json['bridge'] as Map<String, dynamic>? ?? const {};
    final branding = json['branding'] as Map<String, dynamic>? ?? const {};

    PortalTarget? dedicatedTarget;
    PublicConfig? publicConfig;

    if (appMode == AppMode.dedicated) {
      final web = json['web'];
      if (web is! Map<String, dynamic>) {
        throw const TenantConfigException('Dedicated tenants need a "web" section');
      }
      final baseUri = Uri.tryParse(requireString('baseUrl', web));
      if (baseUri == null || baseUri.scheme != 'https' || baseUri.host.isEmpty) {
        throw const TenantConfigException('"web.baseUrl" must be an absolute https URL');
      }
      dedicatedTarget = PortalTarget(
        baseUri: baseUri,
        academyCode: requireString('academyCode'),
        extraHosts: (web['allowedHosts'] as List<dynamic>? ?? const []).whereType<String>().toSet(),
      );
    } else {
      final public = json['public'];
      if (public is! Map<String, dynamic>) {
        throw const TenantConfigException('Public tenants need a "public" section');
      }
      final domains = (public['allowedDomains'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .map((d) => d.trim().toLowerCase())
          .where((d) => d.isNotEmpty)
          .toList();
      if (domains.isEmpty) {
        throw const TenantConfigException('"public.allowedDomains" must list at least one domain');
      }
      final lookupRaw = public['lookupUrl'] as String?;
      final lookupUri = lookupRaw == null ? null : Uri.tryParse(lookupRaw);
      if (lookupRaw != null && (lookupUri == null || lookupUri.scheme != 'https')) {
        throw const TenantConfigException('"public.lookupUrl" must be an https URL');
      }
      publicConfig = PublicConfig(allowedDomains: domains, lookupUri: lookupUri);
    }

    return TenantConfig(
      tenantId: requireString('tenantId'),
      applicationId: requireString('applicationId'),
      appName: requireString('appName'),
      appType: TenantAppType.parse(json['appType'] as String?),
      appMode: appMode,
      tokenStorageKey: (bridge['tokenStorageKey'] as String?)?.trim().isNotEmpty == true
          ? (bridge['tokenStorageKey'] as String).trim()
          : 'access_token',
      dedicatedTarget: dedicatedTarget,
      publicConfig: publicConfig,
      primaryColorOverride: _parseHexColor(branding['primaryColor'] as String?),
    );
  }

  static Color? _parseHexColor(String? hex) {
    if (hex == null) return null;
    final cleaned = hex.replaceFirst('#', '');
    if (cleaned.length != 6) {
      throw TenantConfigException('"branding.primaryColor" must be #RRGGBB, got "$hex"');
    }
    final value = int.tryParse(cleaned, radix: 16);
    if (value == null) {
      throw TenantConfigException('"branding.primaryColor" is not valid hex: "$hex"');
    }
    return Color(0xFF000000 | value);
  }
}

class TenantConfigException implements Exception {
  const TenantConfigException(this.message);
  final String message;

  @override
  String toString() => 'TenantConfigException: $message';
}
