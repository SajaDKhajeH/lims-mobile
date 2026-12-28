import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// The tenant's logo from `assets/branding/logo.png`.
///
/// build_system/build_tenant.py stages that file per tenant: from
/// `tenants/<id>/branding/logo.png` when present, otherwise from the tenant's
/// xxxhdpi launcher icon. Dev builds without it show a neutral placeholder.
/// It stands on the same tile as the logo on the portal's login page.
class TenantLogo extends StatelessWidget {
  const TenantLogo({super.key});

  static const assetPath = 'assets/branding/logo.png';

  static const double _size = 80;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: _size,
      height: _size,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: AppRadii.logo),
      child: Image.asset(
        assetPath,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Icon(Icons.school_rounded, color: scheme.primary, size: _size * 0.6),
      ),
    );
  }
}
