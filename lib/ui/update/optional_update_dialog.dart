import 'package:flutter/material.dart';

import '../../core/update/app_update.dart';
import '../theme/app_tokens.dart';
import 'update_notes_list.dart';

/// What the user chose on the optional update dialog.
enum OptionalUpdateChoice { later, update }

/// Optional update (PLAN_VERSION_CHECK.md §1), shown over the portal.
/// Dismissing it (back, tap outside) counts as "Later".
Future<OptionalUpdateChoice> showOptionalUpdateDialog(BuildContext context, AppUpdate update) async {
  final choice = await showDialog<OptionalUpdateChoice>(
    context: context,
    builder: (_) => OptionalUpdateDialog(update: update),
  );
  return choice ?? OptionalUpdateChoice.later;
}

class OptionalUpdateDialog extends StatelessWidget {
  const OptionalUpdateDialog({super.key, required this.update});

  final AppUpdate update;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('نسخهٔ جدید'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'نسخهٔ ${update.latestVersion} منتشر شده است.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (update.notes.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                UpdateNotesList(notes: update.notes),
              ],
            ],
          ),
        ),
      ),
      actions: [
        // Two buttons of the same width, as in the portal's dialogs.
        Row(
          spacing: AppSpacing.md,
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(OptionalUpdateChoice.later),
                child: const Text('بعداً'),
              ),
            ),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(OptionalUpdateChoice.update),
                child: const Text('به‌روزرسانی'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
