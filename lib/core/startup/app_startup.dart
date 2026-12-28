import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../networking/connectivity_service.dart';
import '../academy/academy.dart';
import '../academy/academy_store.dart';
import '../portal/portal_resolver.dart';
import '../push/push_service.dart';
import '../tenant/tenant_config.dart';
import '../tenant/tenant_manager.dart';
import '../update/app_update.dart';
import '../update/version_check_service.dart';
import '../webview/webview_support.dart';

/// Where the app goes after the splash.
sealed class StartupRoute {
  const StartupRoute();
}

/// Open the portal: dedicated tenant with a known address, or public tenant with a saved academy.
class OpenPortal extends StartupRoute {
  const OpenPortal(this.target, {this.academy});
  final PortalTarget target;
  final Academy? academy;
}

/// Public tenant without a saved academy.
class OpenDiscovery extends StartupRoute {
  const OpenDiscovery();
}

/// Dedicated tenant whose portal address is not known; the user can retry.
class PortalUnavailable extends StartupRoute {
  const PortalUnavailable(this.reason);
  final PortalNotFoundReason reason;
}

/// MIGRATION_SPEC.md §1 routing rules, kept pure so they are unit-tested:
///   Dedicated + portal address     → WebView
///   Dedicated + no portal address  → error with retry
///   Public + cached academy        → WebView (cached academy)
///   Public + no cached academy     → Academy Discovery
StartupRoute resolveStartupRoute(TenantConfig tenant, {Academy? cachedAcademy, PortalResolution? portal}) {
  if (!tenant.isPublic) {
    return switch (portal!) {
      PortalFound(:final target) => OpenPortal(target),
      PortalNotFound(:final reason) => PortalUnavailable(reason),
    };
  }
  if (cachedAcademy != null && tenant.publicConfig!.isAllowedAcademyUri(cachedAcademy.baseUri)) {
    return OpenPortal(cachedAcademy.toTarget(), academy: cachedAcademy);
  }
  return const OpenDiscovery();
}

class StartupResult {
  const StartupResult({required this.tenant, required this.route, this.update, this.outdatedWebView});
  final TenantConfig tenant;
  final StartupRoute route;

  /// A newer published release, or null (up to date, not configured, or the
  /// check failed: fail-open, PLAN_VERSION_CHECK.md §10).
  final AppUpdate? update;

  /// Set when the phone's WebView cannot run the portal.
  final OutdatedWebView? outdatedWebView;
}

/// Runs [service] within [budget]. Any failure or timeout means "no update",
/// so a slow or broken server never blocks or locks the app.
Future<AppUpdate?> checkForUpdate(VersionCheckService? service, {Duration budget = AppStartup.versionCheckBudget}) async {
  if (service == null) return null;
  try {
    return await service.check().timeout(budget);
  } catch (e) {
    debugPrint('AppStartup: version check skipped: $e');
    return null;
  }
}

/// Splash-time initialization (MIGRATION_SPEC.md §3.1).
class AppStartup {
  AppStartup({
    required this.connectivity,
    required this.academyStore,
    required this.pushService,
    required this.portalResolver,
    required this.webViewSupport,
    this.versionCheckFor,
  });

  final ConnectivityService connectivity;
  final AcademyStore academyStore;
  final PushService pushService;
  final PortalResolver portalResolver;
  final WebViewSupport webViewSupport;

  /// Builds the version check for the loaded tenant; null (or a null result)
  /// means no check, e.g. a build without APP_BUILD_NUMBER / API_BASE_URL.
  final VersionCheckService? Function(TenantConfig tenant)? versionCheckFor;

  /// Spec: splash shows for at least 1.5 s, or until initialization finishes.
  static const minimumSplash = Duration(milliseconds: 1500);

  /// FCM is waited for at most this long; it continues in the background.
  static const pushWaitBudget = Duration(seconds: 3);

  /// The version check runs in parallel with FCM and gets the same budget,
  /// so the worst-case splash time does not grow.
  static const versionCheckBudget = Duration(seconds: 3);

  /// Reading the WebView's version loads the WebView, which the portal needs anyway.
  static const webViewCheckBudget = Duration(seconds: 3);

  /// [onTenantLoaded] fires as soon as the config is parsed, so the splash can
  /// show tenant branding (title) while the remaining tasks run.
  Future<StartupResult> run({void Function(TenantConfig tenant)? onTenantLoaded}) async {
    final minimum = Future<void>.delayed(minimumSplash);

    // 1. Load + validate tenant_config.json (throws TenantConfigException).
    final tenant = (await TenantManager.load()).config;
    onTenantLoaded?.call(tenant);

    // 2-6 in parallel: FCM, cached academy (public only), connectivity, version check,
    // portal address (dedicated only), WebView version.
    final results = await Future.wait<Object?>([
      pushService.initialize().timeout(pushWaitBudget, onTimeout: () {}),
      tenant.isPublic ? academyStore.load() : Future<Academy?>.value(),
      connectivity.start(),
      checkForUpdate(versionCheckFor?.call(tenant)),
      tenant.isPublic ? Future<PortalResolution?>.value() : portalResolver.resolve(tenant),
      webViewSupport.findOutdated().timeout(webViewCheckBudget, onTimeout: () => null),
    ]);
    await minimum;

    return StartupResult(
      tenant: tenant,
      route: resolveStartupRoute(
        tenant,
        cachedAcademy: results[1] as Academy?,
        portal: results[4] as PortalResolution?,
      ),
      update: results[3] as AppUpdate?,
      outdatedWebView: results[5] as OutdatedWebView?,
    );
  }
}
