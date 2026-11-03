import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// The tenant's logo from `assets/branding/logo.png`.
///
/// build_system/build_tenant.py stages that file per tenant: from
/// `tenants/<id>/branding/logo.png` when present, otherwise from the tenant's
/// xxxhdpi launcher icon. Dev builds without it show a neutral placeholder.
class TenantLogo extends StatelessWidget {
  const TenantLogo({super.key, this.size = 96});

  static const assetPath = 'assets/branding/logo.png';

  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: AppRadii.all,
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Container(
          width: size,
          height: size,
          color: scheme.primary,
          alignment: Alignment.center,
          child: Icon(Icons.school_rounded, color: scheme.onPrimary, size: size * 0.55),
        ),
      ),
    );
  }
}
