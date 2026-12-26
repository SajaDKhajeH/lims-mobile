import 'dart:io' show InternetAddress, InternetAddressType;

import 'package:flutter/foundation.dart';

/// Local-development overrides. **Inert in release and profile builds** (`kDebugMode` is
/// a compile-time constant there), so none of this can weaken a shipped app.
///
/// Point a dedicated tenant at a portal running on your machine, without asking the server
/// for the academy's address (PortalResolver.overrideUri):
///
///   flutter run --dart-define=DEV_PORTAL_URL=https://192.168.65.1:5173/
///
/// With build_tenant.py (`--run --mode debug`), add the define in the IDE run configuration.
abstract final class DevOverrides {
  static const _portalUrl = String.fromEnvironment('DEV_PORTAL_URL');

  /// The dev portal URL, or null when not set, not https, or not a debug build.
  static Uri? portalUrl({bool debug = kDebugMode, String raw = _portalUrl}) {
    if (!debug || raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    // A port and path are fine here; the shell only loads https (bridge, cookies, mixed content).
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      debugPrint('DevOverrides: ignoring DEV_PORTAL_URL "$raw" (must be an absolute https URL)');
      return null;
    }
    return uri;
  }

  /// Whether a TLS certificate the device does not trust may be accepted for [host].
  ///
  /// Only in debug builds, and only for loopback and private-network hosts: a self-signed
  /// dev server (Vite, Kestrel dev cert) on your machine or LAN. Public hosts are always
  /// verified, so a debug build on a hostile network still rejects forged certificates
  /// for the real portals.
  static bool acceptsUntrustedCertificate(String host, {bool debug = kDebugMode}) =>
      debug && isPrivateOrLoopbackHost(host);

  /// `localhost`, the emulator host alias `10.0.2.2`, and RFC 1918 / loopback / link-local
  /// IPv4 and IPv6 literals. Hostnames other than `localhost` are never private: they could
  /// resolve anywhere.
  @visibleForTesting
  static bool isPrivateOrLoopbackHost(String host) {
    final h = host.toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
    if (h == 'localhost') return true;
    final address = InternetAddress.tryParse(h);
    if (address == null) return false;
    if (address.isLoopback || address.isLinkLocal) return true;
    if (address.type == InternetAddressType.IPv4) {
      final b = address.rawAddress;
      return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168);
    }
    // IPv6 unique local addresses fc00::/7.
    return (address.rawAddress[0] & 0xFE) == 0xFC;
  }
}
