import '../core/payment/payment_link_service.dart';
import '../core/tenant/tenant_config.dart';
import 'js_bridge.dart';

/// Hands pending payment results to the portal page as a
/// `nativepaymentresult` event (see JsBridge contract v3).
///
/// A result is delivered only when the page has finished loading AND is on an
/// allowed host of the current [PortalTarget]; otherwise it stays pending (for
/// the next load, or for `payment.getPendingResult`). It is consumed on
/// delivery, so the portal never receives the same result twice.
class PaymentResultDispatcher {
  PaymentResultDispatcher({
    required this.target,
    required this.paymentLinks,
    required this.currentUrl,
    required this.runScript,
  });

  final PortalTarget target;
  final PaymentLinkService paymentLinks;

  /// The WebView's current URL (injected so this is testable without a WebView).
  final Future<Uri?> Function() currentUrl;
  final Future<void> Function(String source) runScript;

  bool _pageReady = false;
  bool _delivering = false;

  /// Main-frame load started: the old page is going away.
  void onPageLoading() => _pageReady = false;

  /// Main-frame load finished: deliver anything that arrived meanwhile.
  Future<void> onPageLoaded() {
    _pageReady = true;
    return deliver();
  }

  /// Call when a result may have become pending.
  Future<void> deliver() async {
    if (!_pageReady || _delivering || paymentLinks.pending.value == null) return;
    _delivering = true;
    try {
      final url = await currentUrl();
      // Never hand a payment result to a foreign page that ended up in the
      // WebView; it stays pending for the portal.
      if (url == null || !target.isAllowedHost(url)) return;
      final result = paymentLinks.consume();
      if (result == null) return;
      await runScript(JsBridge.paymentEventScript(result));
    } finally {
      _delivering = false;
    }
  }
}
