import 'dart:convert';

import '../tenant/tenant_config.dart';
import 'academy.dart';

/// Result of parsing a scanned academy QR code.
sealed class AcademyQrResult {
  const AcademyQrResult();
}

class AcademyQrValid extends AcademyQrResult {
  const AcademyQrValid(this.academy);
  final Academy academy;
}

/// The code names the academy by its Next `customerId`; `QrAcademyResolver` asks
/// the server for the portal. [fallback] is the address in the code itself, when
/// it is on an allowed domain.
class AcademyQrCustomer extends AcademyQrResult {
  const AcademyQrCustomer(this.customerId, {this.fallback});
  final String customerId;
  final Academy? fallback;
}

class AcademyQrInvalid extends AcademyQrResult {
  const AcademyQrInvalid(this.message);
  final String message;
}

/// Parses registration-desk QR codes (MIGRATION_SPEC.md §3.2 option B).
///
/// Accepted payloads:
///   1. The code of the legacy portal's sign-in page:
///      `https://<portal>/?customerId=1327&ac=<code of the old app>`
///      (written by `PortalQRCodeImage.cs`, also read by the old iOS app)
///   2. A portal URL:   https://192.168.65.1:5173/
///   3. JSON:           {"baseUrl": "https://…", "name": "…", "id": "1327", "branchCode": "…"}
///                      (snake_case keys also accepted)
///
/// The academy URL must be https and under one of the tenant's
/// `public.allowedDomains`, so a QR code can never point the trusted shell
/// (and its JS bridge) at an arbitrary site. Only an address from Novin's server
/// (`customerId`) may be elsewhere.
class AcademyQrParser {
  const AcademyQrParser(this.config);

  final PublicConfig config;

  static const _notAcademy = 'این کیوآر کد متعلق به آموزشگاه نیست';
  static const _untrusted = 'آدرس این کیوآر کد مورد تأیید نیست';

  AcademyQrResult parse(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return const AcademyQrInvalid(_notAcademy);

    Academy? academy;
    if (text.startsWith('{')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) academy = Academy.tryParse(decoded);
      } on FormatException {
        return const AcademyQrInvalid(_notAcademy);
      }
    } else {
      final uri = Uri.tryParse(text);
      if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
        if (uri.scheme != 'https') return const AcademyQrInvalid(_untrusted);
        final customerId = _customerIdOf(uri);
        // Portal root of the scanned page; query/fragment are dropped.
        academy = Academy(
          id: customerId ?? uri.host,
          name: uri.host,
          baseUri: Uri(scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null, path: '/'),
        );
        if (customerId != null) {
          return AcademyQrCustomer(customerId, fallback: config.isAllowedAcademyUri(academy.baseUri) ? academy : null);
        }
      }
    }

    if (academy == null) return const AcademyQrInvalid(_notAcademy);
    if (!config.isAllowedAcademyUri(academy.baseUri)) return const AcademyQrInvalid(_untrusted);
    return AcademyQrValid(academy);
  }

  static String? _customerIdOf(Uri uri) {
    final value = uri.queryParametersAll['customerId']?.firstOrNull;
    return value != null && RegExp(r'^[1-9]\d{0,9}$').hasMatch(value) ? value : null;
  }
}
