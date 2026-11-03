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

class AcademyQrInvalid extends AcademyQrResult {
  const AcademyQrInvalid(this.message);
  final String message;
}

/// Parses registration-desk QR codes (MIGRATION_SPEC.md §3.2 option B).
///
/// Accepted payloads:
///   1. A portal URL:   https://my.afaqdemo.nscom.ir/
///   2. JSON:           {"baseUrl": "https://…", "name": "…", "id": "1327", "branchCode": "…"}
///                      (snake_case keys also accepted)
///
/// The academy URL must be https and under one of the tenant's
/// `public.allowedDomains`, so a QR code can never point the trusted shell
/// (and its JS bridge) at an arbitrary site.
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
        // Portal root of the scanned page; query/fragment are dropped.
        academy = Academy(
          id: uri.host,
          name: uri.host,
          baseUri: Uri(scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null, path: '/'),
        );
      }
    }

    if (academy == null) return const AcademyQrInvalid(_notAcademy);
    if (!config.isAllowedAcademyUri(academy.baseUri)) return const AcademyQrInvalid(_untrusted);
    return AcademyQrValid(academy);
  }
}
