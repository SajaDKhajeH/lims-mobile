import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/academy/academy.dart';
import 'core/academy/academy_lookup_service.dart';
import 'core/academy/academy_store.dart';
import 'core/academy/qr_academy_resolver.dart';
import 'core/payment/payment_link_service.dart';
import 'core/portal/portal_resolver.dart';
import 'core/push/push_service.dart';
import 'core/startup/app_startup.dart';
import 'core/storage/session_store.dart';
import 'core/tenant/tenant_config.dart';
import 'core/update/app_update.dart';
import 'core/update/update_launcher.dart';
import 'core/update/update_prompt_store.dart';
import 'core/update/version_check_service.dart';
import 'core/webview/webview_support.dart';
import 'networking/connectivity_service.dart';
import 'ui/discovery/academy_discovery_screen.dart';
import 'ui/shell/outdated_webview_screen.dart';
import 'ui/shell/portal_unavailable_screen.dart';
import 'ui/shell/web_shell_screen.dart';
import 'ui/splash/splash_screen.dart';
import 'ui/theme/app_theme.dart';
import 'ui/theme/app_tokens.dart';
import 'ui/update/force_update_screen.dart';
import 'ui/update/optional_update_dialog.dart';

/// Root widget and navigation (MIGRATION_SPEC.md §1):
///
///   Splash ─┬─ dedicated + portal address    → WebView
///           ├─ dedicated + no portal address → PortalUnavailable → (retry) WebView
///           ├─ public + cached academy       → WebView
///           └─ public + no cached academy    → AcademyDiscovery → WebView
///
///   WebView (public) ── switch academy ──→ AcademyDiscovery
///
///   Outdated WebView → OutdatedWebViewScreen instead of the routes above
///   Forced update  → ForceUpdateScreen instead of the routes above
///   Optional update → the routes above, then a "Later / Update" dialog
///   (neither after a payment deep link, PLAN_VERSION_CHECK.md §6)
///   A version answer that comes after the splash is applied to the open app.
///
/// The decision itself is `resolveStartupRoute` (core/startup), unit-tested.
class StudentShellApp extends StatefulWidget {
  const StudentShellApp({
    super.key,
    required this.sessionStore,
    required this.academyStore,
    required this.connectivity,
    required this.pushService,
    required this.portalResolver,
    required this.paymentLinks,
    required this.appVersion,
    required this.updatePromptStore,
    required this.updateLauncher,
    required this.webViewSupport,
    required this.qrAcademyResolver,
    this.versionCheckFor,
  });

  final SessionStore sessionStore;
  final AcademyStore academyStore;
  final ConnectivityService connectivity;
  final PushService pushService;
  final PortalResolver portalResolver;
  final PaymentLinkService paymentLinks;
  final String appVersion;
  final UpdatePromptStore updatePromptStore;
  final UpdateLauncher updateLauncher;
  final WebViewSupport webViewSupport;
  final QrAcademyResolver qrAcademyResolver;

  /// The version check for the loaded tenant; null when this build cannot check.
  final VersionCheckService? Function(TenantConfig tenant)? versionCheckFor;

  @override
  State<StudentShellApp> createState() => _StudentShellAppState();
}

class _StudentShellAppState extends State<StudentShellApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  late final _startup = AppStartup(
    connectivity: widget.connectivity,
    academyStore: widget.academyStore,
    pushService: widget.pushService,
    portalResolver: widget.portalResolver,
    webViewSupport: widget.webViewSupport,
    versionCheckFor: widget.versionCheckFor,
  );

  /// Set once the splash has loaded the config; drives the brand color.
  TenantConfig? _tenant;

  /// The forced update screen is open.
  bool _locked = false;

  /// The screen of the app itself, open or behind the lock.
  Widget? _screen;

  NavigatorState get _nav => _navigatorKey.currentState!;

  void _onStartupReady(StartupResult result) {
    setState(() => _tenant = result.tenant);
    // Validate (and replay buffered) payment deep links against this build's tenant.
    widget.paymentLinks.bindTenant(result.tenant.applicationId);

    // The cold-start link is buffered before the splash ends, so a pending
    // result here means this run was opened by a payment deep link.
    final openedByPayment = widget.paymentLinks.pending.value != null;
    final update = result.update;
    switch (resolveUpdateGate(update, openedByPayment: openedByPayment)) {
      case UpdateGate.none:
        _openStartupRoute(result);
      case UpdateGate.force:
        _openForceUpdate(result, update!);
      case UpdateGate.optional:
        _openStartupRoute(result);
        _offerOptionalUpdate(result.tenant, update!);
    }
    if (!openedByPayment) _applyLateUpdate(result);
  }

  /// The version answer came after the splash: the student is already in the app.
  Future<void> _applyLateUpdate(StartupResult result) async {
    final update = await result.lateUpdate;
    if (!mounted) return;
    // A payment result that is on its way to the portal goes first here too.
    switch (resolveUpdateGate(update, openedByPayment: widget.paymentLinks.pending.value != null)) {
      case UpdateGate.none:
        break;
      case UpdateGate.force:
        _openForceUpdate(result, update!);
      case UpdateGate.optional:
        await _offerOptionalUpdate(result.tenant, update!);
    }
  }

  void _openStartupRoute(StartupResult result) {
    if (result.outdatedWebView case final webView?) {
      _replaceWith(OutdatedWebViewScreen(
        webView: webView,
        recheck: widget.webViewSupport.findOutdated,
        onSupported: () => _openRoute(result),
      ));
    } else {
      _openRoute(result);
    }
  }

  void _openRoute(StartupResult result) {
    switch (result.route) {
      case OpenPortal(:final target):
        _openPortal(result.tenant, target);
      case OpenDiscovery():
        _openDiscovery(result.tenant);
      case PortalUnavailable(:final reason):
        _openPortalUnavailable(result.tenant, reason);
    }
  }

  void _openPortalUnavailable(TenantConfig tenant, PortalNotFoundReason reason) {
    _replaceWith(PortalUnavailableScreen(
      reason: reason,
      connectivity: widget.connectivity,
      resolve: () => widget.portalResolver.resolve(tenant),
      onFound: (target) => _openPortal(tenant, target),
    ));
  }

  /// The page of a dedicated app failed to load: the academy may have moved.
  /// Returns true when the portal was reopened at a new address.
  Future<bool> _reopenIfPortalMoved(TenantConfig tenant, PortalTarget current) async {
    final resolution = await widget.portalResolver.resolve(tenant);
    if (!mounted || resolution is! PortalFound || resolution.target.baseUri == current.baseUri) return false;
    _openPortal(tenant, resolution.target);
    return true;
  }

  /// Locks the app. An app that is already open stays behind the lock, so the
  /// student gets the same page back.
  ///
  /// The lock covers it but is not an opaque route: Flutter would stop painting
  /// the WebView, which then stayed black after the lock (Android 14 emulator).
  void _openForceUpdate(StartupResult result, AppUpdate update) {
    final service = widget.versionCheckFor?.call(result.tenant);
    final behind = _screen;
    _locked = true;
    final lock = ForceUpdateScreen(
      update: update,
      applicationId: result.tenant.applicationId,
      launcher: widget.updateLauncher,
      recheck: service?.check ?? () async => null,
      onReleased: (newUpdate) {
        _locked = false;
        final screen = _screen;
        if (screen == null) {
          _openStartupRoute(result);
        } else if (identical(screen, behind)) {
          _nav.pop();
        } else {
          _show(screen);
        }
        if (newUpdate != null) _offerOptionalUpdate(result.tenant, newUpdate);
      },
    );
    if (behind == null) {
      _show(lock);
    } else {
      // The student may be typing in the portal.
      SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      _nav.push(_route(lock, opaque: false));
    }
  }

  Future<void> _offerOptionalUpdate(TenantConfig tenant, AppUpdate update) async {
    final postponed = await widget.updatePromptStore.postponedBuild();
    if (!shouldOfferOptionalUpdate(update, postponed)) return;
    // Let the route transition start so the dialog sits over the new screen.
    await WidgetsBinding.instance.endOfFrame;
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null || !context.mounted) return;
    final choice = await showOptionalUpdateDialog(context, update);
    switch (choice) {
      case OptionalUpdateChoice.later:
        await widget.updatePromptStore.postpone(update.latestBuildNumber);
      case OptionalUpdateChoice.update:
        await widget.updateLauncher.open(update, tenant.applicationId);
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
      reopenIfPortalMoved: tenant.isPublic ? null : () => _reopenIfPortalMoved(tenant, target),
    ));
  }

  void _openDiscovery(TenantConfig tenant) {
    _replaceWith(AcademyDiscoveryScreen(
      tenant: tenant,
      lookupService: AcademyLookupService.forConfig(tenant.publicConfig!),
      qrResolver: widget.qrAcademyResolver,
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
    // The same for a tapped notification and for the push registration.
    widget.pushService.clearPendingOpen();
    unawaited(widget.pushService.rotateToken());
    await widget.sessionStore.clearToken();
    await CookieManager.instance().deleteAllCookies();
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // The plugin has no deleteAllData there.
      await WebStorageManager.instance().removeDataModifiedSince(
        dataTypes: WebsiteDataType.ALL,
        date: DateTime.fromMillisecondsSinceEpoch(0),
      );
    } else {
      await WebStorageManager.instance().deleteAllData();
    }
  }

  /// Opens [screen], or keeps it for later while a forced update locks the app:
  /// work that was running when the lock came must not open a way in.
  void _replaceWith(Widget screen) {
    _screen = screen;
    if (!_locked) _show(screen);
  }

  void _show(Widget screen) => _nav.pushAndRemoveUntil(_route(screen), (_) => false);

  Route<void> _route(Widget screen, {bool opaque = true}) => PageRouteBuilder<void>(
        opaque: opaque,
        pageBuilder: (_, _, _) => screen,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 250),
      );

  @override
  Widget build(BuildContext context) {
    final primary = _tenant?.primaryColorOverride;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: _tenant?.appName ?? '',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(primaryOverride: primary),
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Enforce RTL for the entire tree regardless of device locale.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: AppTheme.systemBars,
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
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
