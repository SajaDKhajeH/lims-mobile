import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Full-screen overlay shown when the device is offline or the portal could
/// not be reached. Covers the WebView's native error page.
class OfflineOverlay extends StatelessWidget {
  const OfflineOverlay({
    super.key,
    required this.isDeviceOffline,
    required this.onRetry,
    this.isRetrying = false,
    this.serverMessage,
    this.onSwitchAcademy,
  });

  /// True when the OS reports no network at all. False means the network is
  /// up but the page failed to load (server down, DNS, timeout).
  final bool isDeviceOffline;
  final VoidCallback onRetry;

  /// Disables the button and shows progress while a retry is running.
  final bool isRetrying;

  /// Replaces the default text while the device is online.
  final String? serverMessage;

  /// Public mode: lets the user leave an academy whose portal is unreachable.
  final VoidCallback? onSwitchAcademy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = isDeviceOffline ? 'اتصال اینترنت برقرار نیست' : 'دسترسی به سرور ممکن نیست';
    final message = isDeviceOffline
        ? 'لطفاً اتصال اینترنت دستگاه را بررسی کنید و دوباره تلاش کنید.'
        : serverMessage ?? 'در بارگذاری صفحه مشکلی پیش آمد. چند لحظه بعد دوباره تلاش کنید.';

    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isDeviceOffline ? Icons.wifi_off_rounded : Icons.cloud_off_rounded,
                    size: 56,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: isRetrying ? null : onRetry,
                      child: isRetrying
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            )
                          : const Text('تلاش مجدد'),
                    ),
                  ),
                  if (onSwitchAcademy != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(onPressed: onSwitchAcademy, child: const Text('تغییر آموزشگاه')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
