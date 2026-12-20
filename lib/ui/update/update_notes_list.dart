import 'package:flutter/material.dart';

import '../../core/update/app_update.dart';
import '../theme/app_tokens.dart';

/// Release notes of the latest release: features first-class, fixes plain.
class UpdateNotesList extends StatelessWidget {
  const UpdateNotesList({super.key, required this.notes});

  final List<UpdateNote> notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final note in notes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  note.isFeature ? Icons.auto_awesome_rounded : Icons.build_circle_outlined,
                  size: 18,
                  color: note.isFeature ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(note.text, style: theme.textTheme.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}
