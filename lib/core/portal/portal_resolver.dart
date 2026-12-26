import 'dart:async';

import 'package:flutter/foundation.dart';

import '../tenant/tenant_config.dart';
import 'portal_url_service.dart';
import 'portal_url_store.dart';

/// Outcome of looking up the portal of a dedicated app.
sealed class PortalResolution {
  const PortalResolution();
}

class PortalFound extends PortalResolution {
  const PortalFound(this.target);
  final PortalTarget target;
}

class PortalNotFound extends PortalResolution {
  const PortalNotFound(this.reason);
  final PortalNotFoundReason reason;
}

enum PortalNotFoundReason {
  /// No answer from the server and no saved address (first start offline).
  unreachable,

  /// The server says the academy has no student portal.
  notConfigured,
}

/// Finds the portal of a dedicated app. The address is never part of the build:
///
///   server answers with an address → use and save it
///   server says "no portal"        → [PortalNotFoundReason.notConfigured], forget the saved one
///   no usable answer in time       → the saved address, else [PortalNotFoundReason.unreachable]
class PortalResolver {
  PortalResolver({
    required this.service,
    required this.store,
    this.overrideUri,
    this.budget = const Duration(seconds: 3),
    this.firstRunBudget = const Duration(seconds: 10),
  });

  /// Null when this build has no `API_BASE_URL`.
  final PortalUrlService? service;
  final PortalUrlStore store;

  /// Debug-only local portal (DevOverrides); skips the server and the store.
  final Uri? overrideUri;

  /// How long to wait for the server when a saved address can be used instead.
  final Duration budget;

  /// How long to wait when there is nothing to fall back to.
  final Duration firstRunBudget;

  Future<PortalResolution> resolve(TenantConfig tenant) async {
    final academyCode = tenant.academyCode!;
    PortalFound found(Uri uri) => PortalFound(PortalTarget(
          baseUri: uri,
          academyCode: academyCode,
          extraHosts: tenant.extraHosts,
        ));

    final override = overrideUri;
    if (override != null) return found(override);

    final saved = await store.load();
    final service = this.service;
    if (service == null) {
      debugPrint('PortalResolver: this build has no API_BASE_URL');
    } else {
      try {
        final uri = await _fetchAndRemember(service, academyCode).timeout(saved == null ? firstRunBudget : budget);
        return uri == null ? const PortalNotFound(PortalNotFoundReason.notConfigured) : found(uri);
      } catch (e) {
        debugPrint('PortalResolver: no answer from the server: $e');
      }
    }
    return saved == null ? const PortalNotFound(PortalNotFoundReason.unreachable) : found(saved);
  }

  /// Not cancelled by the caller's timeout, so a late answer is still saved
  /// for the next start.
  Future<Uri?> _fetchAndRemember(PortalUrlService service, String academyCode) async {
    final uri = await service.fetch(academyCode);
    await (uri == null ? store.clear() : store.save(uri));
    return uri;
  }
}
