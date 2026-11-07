/// Payment-gateway return links: `lims://<applicationId>/payment?status=…&tracking=…`.
///
/// The bank/gateway redirects the browser to this URL after a payment started
/// from the portal; Android routes it back to the tenant's app (see the
/// intent-filter in AndroidManifest.xml, host = this build's applicationId).
library;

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
/// with the backend using [trackingCode] before treating it as paid.
class PaymentResult {
  const PaymentResult({required this.status, required this.trackingCode, required this.receivedAt});

  /// Lower-cased gateway status, e.g. `success`, `failed`, `cancelled`.
  final String status;

  /// Gateway / backend reference used for server-side verification.
  final String? trackingCode;

  final DateTime receivedAt;

  Map<String, Object?> toJson() => {
        'status': status,
        'tracking': trackingCode,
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

  /// Parses [uri] for the tenant [applicationId]. Returns null for anything
  /// that is not exactly this tenant's payment link: other schemes, another
  /// tenant's host, other paths, a missing or malformed `status`, or a
  /// malformed `tracking` value.
  static PaymentResult? parse(Uri uri, {required String applicationId, DateTime? now}) {
    if (uri.scheme.toLowerCase() != scheme) return null;
    if (uri.host.toLowerCase() != applicationId.toLowerCase()) return null;
    if (uri.hasPort || uri.userInfo.isNotEmpty) return null;
    final normalizedPath = uri.path.endsWith('/') ? uri.path.substring(0, uri.path.length - 1) : uri.path;
    if (normalizedPath != path) return null;

    final params = uri.queryParameters;
    final status = params['status'];
    if (status == null || !_status.hasMatch(status)) return null;

    final tracking = params['tracking'];
    if (tracking != null && tracking.isNotEmpty && !_tracking.hasMatch(tracking)) return null;

    return PaymentResult(
      status: status.toLowerCase(),
      trackingCode: (tracking == null || tracking.isEmpty) ? null : tracking,
      receivedAt: now ?? DateTime.now(),
    );
  }
}
