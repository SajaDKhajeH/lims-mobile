import 'package:flutter/material.dart';

import '../../core/startup/app_startup.dart';
import '../../core/tenant/tenant_config.dart';
import '../theme/app_tokens.dart';
import '../widgets/lims_loading.dart';

/// Native splash (MIGRATION_SPEC.md §3.1): the portal's LIMS animation, app
/// title and version while [AppStartup] runs. Reports the result through
/// [onReady]; shows a retryable error if the tenant config is invalid.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.startup,
    required this.appVersion,
    required this.onReady,
  });

  final AppStartup startup;
  final String appVersion;
  final void Function(StartupResult result) onReady;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  String? _title;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    try {
      final result = await widget.startup.run(
        onTenantLoaded: (tenant) {
          if (mounted) setState(() => _title = tenant.appName);
        },
      );
      if (mounted) widget.onReady(result);
    } on TenantConfigException catch (e) {
      // Only reachable with a broken build; CI validation should catch it.
      if (mounted) setState(() => _error = 'پیکربندی برنامه نامعتبر است.\n${e.message}');
    } catch (e) {
      if (mounted) setState(() => _error = 'راه‌اندازی برنامه با خطا مواجه شد.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final padding = MediaQuery.paddingOf(context);

    return Scaffold(
      // No SafeArea: the wordmark stays in the middle of the screen, where
      // Android's start screen and the portal's loading page show it too.
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Center(child: LimsLoading(animate: _error == null)),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.lg, AppSpacing.xl, padding.bottom + AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          AnimatedOpacity(
                            opacity: _title == null ? 0 : 1,
                            duration: const Duration(milliseconds: 250),
                            child: Text(_title ?? ' ', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            _ErrorPanel(message: _error!, onRetry: _run),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // Not "v3.0.0": with Vazirmatn's Persian digits, Latin "v" next to
                  // "۳" reads as the Persian digit seven ("۷۳.۰.۰").
                  Text(
                    'نسخه ${widget.appVersion}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.error),
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton(onPressed: onRetry, child: const Text('تلاش مجدد')),
      ],
    );
  }
}
