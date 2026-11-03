import 'package:flutter/material.dart';

import '../../core/academy/academy.dart';
import '../theme/app_tokens.dart';

/// Bottom sheet listing several academies (MIGRATION_SPEC.md §3.2: name,
/// branch code, logo). Returns the chosen one, or null if dismissed.
Future<Academy?> showAcademyPicker(BuildContext context, List<Academy> academies) {
  return showModalBottomSheet<Academy>(
    context: context,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Text(
                  'آموزشگاه خود را انتخاب کنید',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
                  itemCount: academies.length,
                  separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, i) => _AcademyCard(
                    academy: academies[i],
                    onTap: () => Navigator.of(context).pop(academies[i]),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _AcademyCard extends StatelessWidget {
  const _AcademyCard({required this.academy, required this.onTap});

  final Academy academy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              _AcademyLogo(url: academy.logoUrl),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      academy.name,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    if (academy.branchCode != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'کد شعبه: ${academy.branchCode}',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(Icons.chevron_left_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _AcademyLogo extends StatelessWidget {
  const _AcademyLogo({required this.url});

  final Uri? url;

  static const _size = 48.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: _size,
      height: _size,
      color: scheme.primary.withValues(alpha: 0.1),
      alignment: Alignment.center,
      child: Icon(Icons.school_outlined, color: scheme.primary),
    );
    final logo = url;
    return ClipRRect(
      borderRadius: AppRadii.all,
      child: logo == null || logo.scheme != 'https'
          ? placeholder
          : Image.network(
              logo.toString(),
              width: _size,
              height: _size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }
}
