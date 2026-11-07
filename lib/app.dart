import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/academy/academy.dart';
import 'core/academy/academy_lookup_service.dart';
import 'core/academy/academy_store.dart';
import 'core/payment/payment_link_service.dart';
import 'core/push/push_service.dart';
import 'core/startup/app_startup.dart';
import 'core/storage/session_store.dart';
import 'core/tenant/tenant_config.dart';
import 'networking/connectivity_service.dart';
import 'ui/discovery/academy_discovery_screen.dart';
import 'ui/shell/web_shell_screen.dart';
import 'ui/splash/splash_screen.dart';
import 'ui/theme/app_theme.dart';
import 'ui/theme/app_tokens.dart';

/// Root widget and navigation (MIGRATION_SPEC.md §1):
///
///   Splash ─┬─ dedicated                     → WebView
///           ├─ public + cached academy       → WebView
///           └─ public + no cached academy    → AcademyDiscovery → WebView
///
///   WebView (public) ── switch academy ──→ AcademyDiscovery
///
/// The decision itself is `resolveStartupRoute` (core/startup), unit-tested.
class StudentShellApp extends StatefulWidget {
  const StudentShellApp({
    super.key,
    required this.sessionStore,
    required this.academyStore,
    required this.connectivity,
    required this.pushService,
    required this.paymentLinks,
    required this.appVersion,
  });

  final SessionStore sessionStore;
  final AcademyStore academyStore;
  final ConnectivityService connectivity;
  final PushService pushService;
  final PaymentLinkService paymentLinks;
  final String appVersion;

  @override
  State<StudentShellApp> createState() => _StudentShellAppState();
}

class _StudentShellAppState extends State<StudentShellApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  late final _startup = AppStartup(
    connectivity: widget.connectivity,
    academyStore: widget.academyStore,
    pushService: widget.pushService,
  );

  /// Set once the splash has loaded the config; drives the brand color.
  TenantConfig? _tenant;

  NavigatorState get _nav => _navigatorKey.currentState!;

  void _onStartupReady(StartupResult result) {
    setState(() => _tenant = result.tenant);
    // Validate (and replay buffered) payment deep links against this build's tenant.
    widget.paymentLinks.bindTenant(result.tenant.applicationId);
    switch (result.route) {
      case OpenPortal(:final target):
        _openPortal(result.tenant, target);
      case OpenDiscovery():
        _openDiscovery(result.tenant);
    }
  }

  void _openPortal(TenantConfig tenant, PortalTarget target) {
    _replaceWith(WebShellScreen(
      // A new key per target guarantees a fresh WebView (and bridge) when the
      // academy changes.
      key: ValueKey(target.baseUri),
      tenant: tenant,
      target: target,
      sessionStore: widget.sessionStore,
      connectivity: widget.connectivity,
      pushService: widget.pushService,
      paymentLinks: widget.paymentLinks,
      appVersion: widget.appVersion,
      onSwitchAcademy: tenant.isPublic ? () => _confirmSwitchAcademy(tenant) : null,
    ));
  }

  void _openDiscovery(TenantConfig tenant) {
    _replaceWith(AcademyDiscoveryScreen(
      tenant: tenant,
      lookupService: AcademyLookupService.forConfig(tenant.publicConfig!),
      onAcademySelected: (academy) => _selectAcademy(tenant, academy),
    ));
  }

  Future<void> _selectAcademy(TenantConfig tenant, Academy academy) async {
    // A session belongs to one academy: never carry a token or cookies over.
    await _clearWebSession();
    await widget.academyStore.save(academy);
    if (mounted) _openPortal(tenant, academy.toTarget());
  }

  Future<void> _confirmSwitchAcademy(TenantConfig tenant) async {
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => const _SwitchAcademySheet(),
    );
    if (confirmed != true) return;
    await _clearWebSession();
    await widget.academyStore.clear();
    if (mounted) _openDiscovery(tenant);
  }

  Future<void> _clearWebSession() async {
    // A payment result for academy A must never reach academy B's portal.
    widget.paymentLinks.clear();
    await widget.sessionStore.clearToken();
    await CookieManager.instance().deleteAllCookies();
    await WebStorageManager.instance().deleteAllData();
  }

  void _replaceWith(Widget screen) {
    _nav.pushAndRemoveUntil(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => screen,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 250),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = _tenant?.primaryColorOverride;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: _tenant?.appName ?? '',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(primaryOverride: primary),
      darkTheme: AppTheme.dark(primaryOverride: primary),
      themeMode: ThemeMode.system,
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Enforce RTL for the entire tree regardless of device locale.
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: SplashScreen(
        startup: _startup,
        appVersion: widget.appVersion,
        onReady: _onStartupReady,
      ),
    );
  }
}

class _SwitchAcademySheet extends StatelessWidget {
  const _SwitchAcademySheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'تغییر آموزشگاه',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'با تغییر آموزشگاه، از حساب کاربری فعلی خارج می‌شوید.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('تغییر آموزشگاه'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('انصراف'),
            ),
          ],
        ),
      ),
    );
  }
}
