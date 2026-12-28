/// Payment-gateway return links:
/// `lims://<applicationId>/payment?status=…&tracking=…[&session=…][&synced=true|false]`.
///
/// The bank/gateway redirects the browser to this URL after a payment started
/// from the portal; Android routes it back to the tenant's app (see the
/// intent-filter in AndroidManifest.xml, host = this build's applicationId).
///
/// The portal builds the link: the gateway returns to its https receipt page
/// in the phone's browser (Finance adds `App=<applicationId>` to that URL),
/// and the page forwards the result here.
///
/// iOS cannot route by host: with two LIMS apps on one phone, either may get a
/// `lims://` link. There the app also accepts its bundle id as the scheme,
/// `<bundleId>://payment?…`, which no other app has.
library;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

/// The callback URL the portal should hand to the payment gateway.
/// Host is lowercase: Android matches custom-scheme hosts case-sensitively and
/// browsers lowercase hosts, so mixed-case ids (e.g. `Ir.shimamehr.parent`)
/// must be registered and sent in lowercase.
Uri paymentCallbackUri(String applicationId) =>
    Uri(scheme: PaymentDeepLink.scheme, host: applicationId.toLowerCase(), path: PaymentDeepLink.path);

/// A payment result received from a deep link.
///
/// UNVERIFIED by design: any app on the device can fire a custom-scheme link,
/// so [status] is only a hint for the UI. The portal must confirm the payment
/// with the backend using [trackingCode] / [session] before treating it as paid.
class PaymentResult {
  const PaymentResult({
    required this.status,
    required this.trackingCode,
    required this.receivedAt,
    this.session,
    this.synced,
  });

  /// Lower-cased gateway status, e.g. `success`, `failed`, `cancelled`.
  final String status;

  /// Gateway / backend reference used for server-side verification
  /// (the legacy gateway's `TransactionNumber`).
  final String? trackingCode;

  /// Finance pay session id (a GUID), used by the portal's receipt page and
  /// to retry a failed payment.
  final String? session;

  /// Whether the payment is already recorded in the legacy system
  /// (`IsSynced`); null when the gateway did not say.
  final bool? synced;

  final DateTime receivedAt;

  Map<String, Object?> toJson() => {
        'status': status,
        'tracking': trackingCode,
        'session': session,
        'synced': synced,
        'receivedAt': receivedAt.toUtc().toIso8601String(),
        'verified': false,
      };
}

abstract final class PaymentDeepLink {
  static const scheme = 'lims';
  static const path = '/payment';

  // Strict formats: values end up in a JS event payload and in the portal UI.
  // jsonEncode already prevents script injection; these reject garbage early.
  static final _status = RegExp(r'^[A-Za-z_-]{1,32}$');
  static final _tracking = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _session = RegExp(r'^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$');

  /// Parses [uri] for the tenant [applicationId]. Returns null for anything
  /// that is not exactly this tenant's payment link: other schemes, another
  /// tenant's host, other paths, a missing or malformed `status`, or a
  /// malformed `tracking`, `session` (GUID) or `synced` (true/false) value.
  static PaymentResult? parse(Uri uri, {required String applicationId, DateTime? now}) {
    if (uri.hasPort || uri.userInfo.isNotEmpty) return null;
    final normalizedPath = uri.path.endsWith('/') ? uri.path.substring(0, uri.path.length - 1) : uri.path;
    final id = applicationId.toLowerCase();
    final isShared = uri.scheme == scheme && uri.host.toLowerCase() == id && normalizedPath == path;
    final isOwn = defaultTargetPlatform == TargetPlatform.iOS &&
        uri.scheme == id &&
        '/${uri.host.toLowerCase()}' == path &&
        normalizedPath.isEmpty;
    if (!isShared && !isOwn) return null;

    final params = uri.queryParameters;
    final status = params['status'];
    if (status == null || !_status.hasMatch(status)) return null;

    final tracking = params['tracking'];
    if (tracking != null && tracking.isNotEmpty && !_tracking.hasMatch(tracking)) return null;

    final session = params['session'];
    if (session != null && session.isNotEmpty && !_session.hasMatch(session)) return null;

    final bool? synced;
    switch (params['synced']?.toLowerCase()) {
      case null || '':
        synced = null;
      case 'true':
        synced = true;
      case 'false':
        synced = false;
      default:
        return null;
    }

    return PaymentResult(
      status: status.toLowerCase(),
      trackingCode: (tracking == null || tracking.isEmpty) ? null : tracking,
      session: (session == null || session.isEmpty) ? null : session.toLowerCase(),
      synced: synced,
      receivedAt: now ?? DateTime.now(),
    );
  }
}
