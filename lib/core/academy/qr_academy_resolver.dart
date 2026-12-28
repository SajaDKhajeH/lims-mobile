import 'package:flutter/foundation.dart';

import '../portal/portal_url_service.dart';
import 'academy.dart';
import 'academy_qr_parser.dart';

/// Finds the portal of an academy QR code that carries a `customerId`.
///
/// The server's answer wins over the address in the code: a printed code stays
/// valid after the academy changes its domain, and the address needs no check
/// against `public.allowedDomains`, because it comes from Novin.
class QrAcademyResolver {
  const QrAcademyResolver(this._service);

  /// Null in a build without `API_BASE_URL`.
  final PortalUrlService? _service;

  static const noPortal = 'این آموزشگاه هنوز پورتال جدید ندارد. لطفاً با آموزشگاه تماس بگیرید.';
  static const noAnswer = 'پاسخی از سرور دریافت نشد. اتصال اینترنت را بررسی کنید و دوباره تلاش کنید.';

  /// The academy, or the message to show.
  Future<(Academy?, String?)> resolve(AcademyQrCustomer qr) async {
    try {
      final uri = await (_service ?? (throw const PortalUrlException('no API_BASE_URL'))).fetch(qr.customerId);
      if (uri == null) return (null, noPortal);
      return (Academy(id: qr.customerId, name: uri.host, baseUri: uri, isVerified: true), null);
    } on PortalUrlException catch (e) {
      debugPrint('QrAcademyResolver: $e');
      final fallback = qr.fallback;
      return fallback == null ? (null, noAnswer) : (fallback, null);
    }
  }
}
