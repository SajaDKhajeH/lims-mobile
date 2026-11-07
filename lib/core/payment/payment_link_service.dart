import 'dart:async';

import 'package:flutter/foundation.dart';

import 'payment_deep_link.dart';

/// Receives deep links for the whole app lifetime and keeps the latest valid
/// payment result for this tenant until the portal consumes it.
///
/// Started in main() before the tenant config is loaded, because the link
/// that cold-starts the app arrives immediately; links are buffered until
/// [bindTenant] provides the applicationId to validate against.
class PaymentLinkService {
  PaymentLinkService(this._links, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// A result the user did not see within this window is stale (e.g. the
  /// app was opened from an old link in the browser history).
  static const maxAge = Duration(minutes: 30);

  final Stream<Uri> _links;
  final DateTime Function() _clock;
  final _buffered = <Uri>[];
  StreamSubscription<Uri>? _subscription;
  String? _applicationId;

  /// Latest undelivered result; null when there is none.
  final ValueNotifier<PaymentResult?> pending = ValueNotifier(null);

  void start() {
    _subscription ??= _links.listen(_onLink, onError: (Object e) => debugPrint('PaymentLinkService: $e'));
  }

  /// Called once the tenant config is loaded; replays buffered links.
  void bindTenant(String applicationId) {
    _applicationId = applicationId;
    final buffered = List.of(_buffered);
    _buffered.clear();
    buffered.forEach(_onLink);
  }

  void _onLink(Uri uri) {
    final applicationId = _applicationId;
    if (applicationId == null) {
      _buffered.add(uri);
      return;
    }
    final result = PaymentDeepLink.parse(uri, applicationId: applicationId, now: _clock());
    if (result == null) {
      debugPrint('PaymentLinkService: ignored link $uri');
      return;
    }
    pending.value = result;
  }

  /// Returns the pending result once (then clears it), or null if none or stale.
  PaymentResult? consume() {
    final result = pending.value;
    pending.value = null;
    if (result == null || _clock().difference(result.receivedAt) > maxAge) return null;
    return result;
  }

  /// Drops any pending result. Called when the academy changes: a payment
  /// made in academy A must never be reported to academy B's portal.
  void clear() => pending.value = null;

  Future<void> dispose() async {
    await _subscription?.cancel();
    pending.dispose();
  }
}
