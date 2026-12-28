import 'package:flutter/material.dart';

import '../../core/webview/webview_support.dart';
import '../theme/app_tokens.dart';
import '../widgets/tenant_logo.dart';
import 'external_links.dart';

/// Shown instead of the portal when the phone's WebView cannot run it.
/// Without this the student would see an empty white page.
class OutdatedWebViewScreen extends StatefulWidget {
  const OutdatedWebViewScreen({
    super.key,
    required this.webView,
    required this.recheck,
    required this.onSupported,
    this.open = openExternally,
  });

  final OutdatedWebView webView;
  final Future<OutdatedWebView?> Function() recheck;
  final VoidCallback onSupported;
  final Future<bool> Function(Uri uri) open;

  static const _systemWebView = 'com.google.android.webview';

  /// Chrome is the WebView of most phones with Android 7 to 9.
  static bool isChrome(OutdatedWebView webView) => webView.packageName == 'com.android.chrome';

  /// The links to try, best first: any installed store, then the browser.
  static List<Uri> storeLinks(OutdatedWebView webView) {
    final query = {'id': webView.packageName ?? _systemWebView};
    return [
      Uri(scheme: 'market', host: 'details', queryParameters: query),
      Uri.https('play.google.com', '/store/apps/details', query),
    ];
  }

  @override
  State<OutdatedWebViewScreen> createState() => _OutdatedWebViewScreenState();
}

class _OutdatedWebViewScreenState extends State<OutdatedWebViewScreen> with WidgetsBindingObserver {
  bool _checking = false;
  bool _storeFailed = false;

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

  /// Android normally closes the app when its WebView is updated. If it did
  /// not, the student comes back to this screen.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _recheck();
  }

  Future<void> _recheck() async {
    if (_checking) return;
    _checking = true;
    final outdated = await widget.recheck();
    _checking = false;
    if (mounted && outdated == null) widget.onSupported();
  }

  Future<void> _openStore() async {
    setState(() => _storeFailed = false);
    for (final uri in OutdatedWebViewScreen.storeLinks(widget.webView)) {
      if (await widget.open(uri)) return;
    }
    if (mounted) setState(() => _storeFailed = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = OutdatedWebViewScreen.isChrome(widget.webView) ? 'Chrome' : 'Android System WebView';
    return Scaffold(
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
                    'مرورگر گوشی قدیمی است',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'برای نمایش پورتال، برنامهٔ «$app» را در گوشی به‌روز کنید و بعد دوباره وارد این برنامه شوید.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton(onPressed: _openStore, child: const Text('به‌روزرسانی')),
                  if (_storeFailed) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'باز کردن فروشگاه ممکن نشد. «$app» را از فروشگاه برنامهٔ گوشی به‌روز کنید.',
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
    );
  }
}
