import '../tenant/tenant_config.dart';

/// An academy the user can open in public mode.
class Academy {
  const Academy({
    required this.id,
    required this.name,
    required this.baseUri,
    this.branchCode,
    this.logoUrl,
    this.isVerified = false,
  });

  /// Academy identifier forwarded to the portal (legacy coded AcademyId).
  final String id;
  final String name;
  final Uri baseUri;
  final String? branchCode;
  final Uri? logoUrl;

  /// Novin's server gave [baseUri], so it needs no check against
  /// `public.allowedDomains`. Not part of the JSON below: a QR code must not be
  /// able to claim it. `AcademyStore` keeps it.
  final bool isVerified;

  PortalTarget toTarget() => PortalTarget(baseUri: baseUri, academyCode: id);

  /// Parses an academy from the lookup API or a persisted record. Accepts both
  /// camelCase and snake_case keys. Returns null if required fields are
  /// missing or invalid, so one bad record never breaks a whole list.
  static Academy? tryParse(Map<String, dynamic> json) {
    String? str(List<String> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
        if (v is num) return v.toString();
      }
      return null;
    }

    final baseUri = Uri.tryParse(str(['baseUrl', 'base_url']) ?? '');
    if (baseUri == null || baseUri.scheme != 'https' || baseUri.host.isEmpty) return null;

    final logo = str(['logoUrl', 'logo_url']);
    return Academy(
      id: str(['id', 'academyCode', 'academy_code']) ?? baseUri.host,
      name: str(['name', 'academyName', 'academy_name']) ?? baseUri.host,
      baseUri: baseUri,
      branchCode: str(['branchCode', 'branch_code']),
      logoUrl: logo == null ? null : Uri.tryParse(logo),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUri.toString(),
        if (branchCode != null) 'branchCode': branchCode,
        if (logoUrl != null) 'logoUrl': logoUrl.toString(),
      };
}
