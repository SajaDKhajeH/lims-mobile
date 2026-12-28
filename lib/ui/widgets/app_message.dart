import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// The kinds of the portal's toast, with its colors (`src/components/Toast`).
enum MessageKind {
  info(Color(0xFFE6F6FA), Color(0xFF00A0D0), Color(0xFF005872), Icons.info_outline_rounded),
  success(Color(0xFFEBFAF3), Color(0xFF33B97D), Color(0xFF1F704B), Icons.check_circle_outline_rounded),
  error(Color(0xFFFCEBEC), Color(0xFFC8303F), Color(0xFF791D26), Icons.error_outline_rounded);

  const MessageKind(this.background, this.iconColor, this.textColor, this.icon);

  final Color background;
  final Color iconColor;
  final Color textColor;
  final IconData icon;
}

/// A short message that looks like the portal's toast. It stays at the bottom,
/// where it does not cover the header of the open portal page.
void showAppMessage(
  BuildContext context,
  String text, {
  MessageKind kind = MessageKind.info,
  Duration duration = const Duration(seconds: 6),
  ({String label, VoidCallback onPressed})? action,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      backgroundColor: kind.background,
      padding: EdgeInsets.fromLTRB(action == null ? AppSpacing.md : 0, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
      duration: duration,
      persist: false,
      content: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Icon(kind.icon, color: kind.iconColor, size: 24),
          ),
          Expanded(
            child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(color: kind.textColor)),
          ),
        ],
      ),
      action: action == null
          ? null
          : SnackBarAction(label: action.label, textColor: kind.textColor, onPressed: action.onPressed),
    ));
}
