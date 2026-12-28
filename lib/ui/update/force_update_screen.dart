import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/update/app_update.dart';
import '../../core/update/update_launcher.dart';
import '../theme/app_tokens.dart';
import '../widgets/tenant_logo.dart';
import 'update_notes_list.dart';

/// Forced update (PLAN_VERSION_CHECK.md §1): the portal does not open.
///
/// There is no way into the app from here. Back leaves the app, also when the
/// portal is open behind this screen. When the user returns to the app (e.g. from the store), the
/// server is asked again: if it no longer forces an update, [onReleased]
/// continues the normal startup with the new answer.
class ForceUpdateScreen extends StatefulWidget {
  const ForceUpdateScreen({
    super.key,
    required this.update,
    required this.applicationId,
    required this.launcher,
    required this.recheck,
    required this.onReleased,
  });

  final AppUpdate update;
  final String applicationId;
  final UpdateLauncher launcher;

  /// Asks the server again. Throws when the server could not answer; the
  /// screen then stays (only an answer from the server releases it).
  final Future<AppUpdate?> Function() recheck;

  /// Called with the new answer (null or an optional update).
  final void Function(AppUpdate? update) onReleased;

  @override
  State<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends State<ForceUpdateScreen> with WidgetsBindingObserver {
  late AppUpdate _update = widget.update;
  bool _checking = false;
  bool _released = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _recheck();
  }

  Future<void> _recheck() async {
    if (_checking || _released) return;
    setState(() => _checking = true);
    try {
      final update = await widget.recheck();
      if (!mounted) return;
      if (update == null || !update.isForce) {
        _released = true;
        widget.onReleased(update);
        return;
      }
      setState(() => _update = update);
    } catch (e) {
      debugPrint('ForceUpdateScreen: recheck failed: $e');
    } finally {
      if (mounted && !_released) setState(() => _checking = false);
    }
  }

  Future<void> _openStore() async {
    setState(() => _message = null);
    final opened = await widget.launcher.open(_update, widget.applicationId);
    if (!opened && mounted) {
      setState(() => _message = defaultTargetPlatform == TargetPlatform.iOS
          ? 'باز کردن صفحهٔ به‌روزرسانی ممکن نشد. با آموزشگاه تماس بگیرید.'
          : 'باز کردن فروشگاه ممکن نشد. برنامه را از کافه‌بازار به‌روز کنید.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: TenantLogo(size: 96)),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'به‌روزرسانی لازم است',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'برای ادامهٔ استفاده، برنامه را به نسخهٔ ${_update.latestVersion} به‌روز کنید.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    if (_update.notes.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.lg),
                      UpdateNotesList(notes: _update.notes),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    FilledButton(
                      onPressed: _checking ? null : _openStore,
                      child: const Text('به‌روزرسانی'),
                    ),
                    if (_checking) ...[
                      const SizedBox(height: AppSpacing.md),
                      const Center(
                        child: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
                      ),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        _message!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: AppColors.error),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
