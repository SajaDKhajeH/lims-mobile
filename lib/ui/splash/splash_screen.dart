import 'package:flutter/material.dart';

import '../../core/startup/app_startup.dart';
import '../../core/tenant/tenant_config.dart';
import '../theme/app_tokens.dart';
import '../widgets/tenant_logo.dart';

/// Native splash (MIGRATION_SPEC.md §3.1): tenant logo, app title, loading
/// indicator and version while [AppStartup] runs. Reports the result through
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
    final scheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const TenantLogo(size: 112),
                      const SizedBox(height: AppSpacing.lg),
                      AnimatedOpacity(
                        opacity: _title == null ? 0 : 1,
                        duration: const Duration(milliseconds: 250),
                        child: Text(
                          _title ?? ' ',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      if (_error == null)
                        SizedBox.square(
                          dimension: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.primary),
                        )
                      else
                        _ErrorPanel(message: _error!, onRetry: _run),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              // Not "v3.0.0": with Vazirmatn's Persian digits, Latin "v" next to
              // "۳" reads as the Persian digit seven ("۷۳.۰.۰").
              child: Text(
                'نسخه ${widget.appVersion}',
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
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
